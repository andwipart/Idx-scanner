import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  Standby.init();
  runApp(const IdxScannerApp());
}

class IdxScannerApp extends StatelessWidget {
  const IdxScannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'IDX Stock Scanner',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF00C896),
        scaffoldBackgroundColor: const Color(0xFF0D1117),
        cardTheme: CardThemeData(
          color: const Color(0xFF161B22),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFF21262D)),
          ),
        ),
      ),
      home: const ScannerHomePage(),
    );
  }
}

class CandleData {
  final double open;
  final double high;
  final double low;
  final double close;
  final double volume;
  final double? sma20;

  const CandleData({
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    required this.volume,
    this.sma20,
  });

  bool get isBullish => close >= open;
}

class FundamentalData {
  final double? marketCap;
  final double? peTrailing;
  final double? pbv;
  final double? eps;
  final double? dividendYieldPct;
  final String? error;

  const FundamentalData({
    this.marketCap,
    this.peTrailing,
    this.pbv,
    this.eps,
    this.dividendYieldPct,
    this.error,
  });
}

class TradePlan {
  final double entryLow;
  final double entryHigh;
  final double sl;
  final double tp1;
  final double tp2;
  final double riskPct;
  final double reward1Pct;
  final double reward2Pct;
  final double rrRatio;
  final String aiAction;
  final String aiSummary;

  const TradePlan({
    required this.entryLow,
    required this.entryHigh,
    required this.sl,
    required this.tp1,
    required this.tp2,
    required this.riskPct,
    required this.reward1Pct,
    required this.reward2Pct,
    required this.rrRatio,
    required this.aiAction,
    required this.aiSummary,
  });
}

class StockScanResult {
  final String ticker;
  final String companyName;
  final double price;
  final double changePct;
  final double prevClose;
  final double volume;
  final double avgVolume10;
  final double volumeRatio;
  final double rsi14;
  final double sma20;
  final double high1m;
  final double low1m;
  final double? high52w;
  final double? low52w;
  final String signal;
  final int buyScore;
  final bool isLayakBeli;
  final List<String> buyReasons;
  final List<String> riskNotes;
  final List<CandleData> candles;
  final TradePlan plan;

  const StockScanResult({
    required this.ticker,
    required this.companyName,
    required this.price,
    required this.changePct,
    required this.prevClose,
    required this.volume,
    required this.avgVolume10,
    required this.volumeRatio,
    required this.rsi14,
    required this.sma20,
    required this.high1m,
    required this.low1m,
    this.high52w,
    this.low52w,
    required this.signal,
    required this.buyScore,
    required this.isLayakBeli,
    required this.buyReasons,
    required this.riskNotes,
    required this.candles,
    required this.plan,
  });

  double get distSma20Pct => sma20 > 0 ? ((price - sma20) / sma20) * 100 : 0.0;
}

class FetchOutcome {
  final StockScanResult? stock;
  final String? error;

  const FetchOutcome({this.stock, this.error});
}

class YahooFinanceService {
  static const Map<String, String> _headers = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
    'Accept': 'application/json,text/plain,*/*',
    'Accept-Language': 'en-US,en;q=0.9',
  };

  static Future<FetchOutcome> fetchStock(String rawTicker) async {
    final clean = rawTicker.trim().toUpperCase().replaceAll('.JK', '');
    if (clean.isEmpty) {
      return const FetchOutcome(error: 'Kode kosong');
    }

    final hosts = [
      'query1.finance.yahoo.com',
      'query2.finance.yahoo.com',
    ];

    String lastError = 'Tidak ada respon';

    for (final host in hosts) {
      final uri = Uri.parse(
        'https://$host/v8/finance/chart/$clean.JK?range=3mo&interval=1d',
      );
      try {
        final response = await http
            .get(uri, headers: _headers)
            .timeout(const Duration(seconds: 12));

        if (response.statusCode != 200) {
          lastError = 'HTTP ${response.statusCode}';
          continue;
        }

        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final chart = decoded['chart'] as Map<String, dynamic>?;
        final errObj = chart?['error'];
        if (errObj != null) {
          lastError = 'Yahoo: ${errObj.toString()}';
          continue;
        }

        final results = chart?['result'] as List<dynamic>?;
        if (results == null || results.isEmpty) {
          lastError = 'Data kosong ($clean.JK)';
          continue;
        }

        final item = results.first as Map<String, dynamic>;
        final meta = (item['meta'] as Map<String, dynamic>?) ?? {};
        final indicators = (item['indicators'] as Map<String, dynamic>?) ?? {};
        final quoteList = (indicators['quote'] as List<dynamic>?) ?? [];
        if (quoteList.isEmpty) {
          lastError = 'Quote kosong';
          continue;
        }

        final quote = quoteList.first as Map<String, dynamic>;
        final opensRaw = (quote['open'] as List<dynamic>?) ?? [];
        final highsRaw = (quote['high'] as List<dynamic>?) ?? [];
        final lowsRaw = (quote['low'] as List<dynamic>?) ?? [];
        final closesRaw = (quote['close'] as List<dynamic>?) ?? [];
        final volsRaw = (quote['volume'] as List<dynamic>?) ?? [];

        final len = [
          opensRaw.length,
          highsRaw.length,
          lowsRaw.length,
          closesRaw.length,
          volsRaw.length,
        ].reduce(min);

        final allCandles = <CandleData>[];
        final closes = <double>[];
        final volumes = <double>[];
        final highs = <double>[];
        final lows = <double>[];

        for (int i = 0; i < len; i++) {
          final o = opensRaw[i];
          final h = highsRaw[i];
          final l = lowsRaw[i];
          final c = closesRaw[i];
          final v = volsRaw[i];
          if (o is num && h is num && l is num && c is num) {
            final cd = c.toDouble();
            final vd = v is num ? v.toDouble() : 0.0;
            closes.add(cd);
            volumes.add(vd);
            highs.add(h.toDouble());
            lows.add(l.toDouble());

            double? smaPoint;
            if (closes.length >= 20) {
              final s = closes.sublist(closes.length - 20);
              smaPoint = s.reduce((a, b) => a + b) / 20.0;
            }
            allCandles.add(CandleData(
              open: o.toDouble(),
              high: h.toDouble(),
              low: l.toDouble(),
              close: cd,
              volume: vd,
              sma20: smaPoint,
            ));
          }
        }

        if (closes.length < 2 || allCandles.length < 2) {
          lastError = 'Histori kurang (<2 hari)';
          continue;
        }

        final displayCandles = allCandles.length > 30
            ? allCandles.sublist(allCandles.length - 30)
            : allCandles;

        final companyName = (meta['shortName'] as String?) ??
            (meta['longName'] as String?) ??
            clean;

        final latestPrice =
            (meta['regularMarketPrice'] as num?)?.toDouble() ?? closes.last;
        final prevClose = closes.length >= 2
            ? closes[closes.length - 2]
            : ((meta['chartPreviousClose'] as num?)?.toDouble() ?? latestPrice);

        final changePct =
            prevClose > 0 ? ((latestPrice - prevClose) / prevClose) * 100 : 0.0;

        final latestVol = (meta['regularMarketVolume'] as num?)?.toDouble() ??
            (volumes.isNotEmpty ? volumes.last : 0.0);

        double avgVol10 = latestVol;
        if (volumes.length >= 3) {
          final historyEnd = volumes.length - 1;
          final historyStart = max(0, historyEnd - 10);
          final slice = volumes.sublist(historyStart, historyEnd);
          if (slice.isNotEmpty) {
            avgVol10 = slice.reduce((a, b) => a + b) / slice.length;
          }
        }
        final volRatio = avgVol10 > 0 ? latestVol / avgVol10 : 1.0;

        final rsi14 = _calculateRsi(closes, period: 14);
        final smaSlice =
            closes.length >= 20 ? closes.sublist(closes.length - 20) : closes;
        final sma20 = smaSlice.reduce((a, b) => a + b) / smaSlice.length;

        final recentHighs =
            highs.length >= 20 ? highs.sublist(highs.length - 20) : highs;
        final recentLows =
            lows.length >= 20 ? lows.sublist(lows.length - 20) : lows;
        final high1m =
            recentHighs.isNotEmpty ? recentHighs.reduce(max) : latestPrice;
        final low1m =
            recentLows.isNotEmpty ? recentLows.reduce(min) : latestPrice;

        final recent5Lows =
            lows.length >= 5 ? lows.sublist(lows.length - 5) : lows;
        final low5d =
            recent5Lows.isNotEmpty ? recent5Lows.reduce(min) : latestPrice * 0.95;

        final high52w = (meta['fiftyTwoWeekHigh'] as num?)?.toDouble();
        final low52w = (meta['fiftyTwoWeekLow'] as num?)?.toDouble();

        final signal =
            _classifySignal(changePct, volRatio, rsi14, latestPrice, sma20);

        final eval = _evaluateLayakBeli(
          price: latestPrice,
          changePct: changePct,
          volumeRatio: volRatio,
          rsi14: rsi14,
          sma20: sma20,
          high1m: high1m,
          lastCandle: displayCandles.last,
        );

        final plan = _buildTradePlan(
          price: latestPrice,
          sma20: sma20,
          low5d: low5d,
          high1m: high1m,
          rsi14: rsi14,
          volumeRatio: volRatio,
          changePct: changePct,
          buyScore: eval.score,
          isLayakBeli: eval.isLayakBeli,
        );

        return FetchOutcome(
          stock: StockScanResult(
            ticker: clean,
            companyName: companyName,
            price: latestPrice,
            changePct: changePct,
            prevClose: prevClose,
            volume: latestVol,
            avgVolume10: avgVol10,
            volumeRatio: volRatio,
            rsi14: rsi14,
            sma20: sma20,
            high1m: high1m,
            low1m: low1m,
            high52w: high52w,
            low52w: low52w,
            signal: signal,
            buyScore: eval.score,
            isLayakBeli: eval.isLayakBeli,
            buyReasons: eval.reasons,
            riskNotes: eval.risks,
            candles: displayCandles,
            plan: plan,
          ),
        );
      } catch (e) {
        final msg = e.toString();
        if (msg.contains('TimeoutException')) {
          lastError = 'Timeout';
        } else if (msg.contains('SocketException')) {
          lastError = 'Tidak ada koneksi / izin internet';
        } else {
          lastError = msg.length > 60 ? '${msg.substring(0, 60)}...' : msg;
        }
        continue;
      }
    }

    return FetchOutcome(error: lastError);
  }

  static TradePlan _buildTradePlan({
    required double price,
    required double sma20,
    required double low5d,
    required double high1m,
    required double rsi14,
    required double volumeRatio,
    required double changePct,
    required int buyScore,
    required bool isLayakBeli,
  }) {
    final entryLow = max(1.0, (price * 0.985).roundToDouble());
    final entryHigh = max(entryLow, (price * 1.005).roundToDouble());
    final midEntry = (entryLow + entryHigh) / 2.0;

    // Support & Stop Loss: di bawah Low 5H atau maks risiko ~6%, min ~3.5%
    double rawSl = min(low5d * 0.99, midEntry * 0.96);
    final minAllowedSl = midEntry * 0.935; // batas maksimal rugi ~6.5%
    final maxAllowedSl = midEntry * 0.97; // minimal jarak ~3%
    double sl = rawSl.clamp(minAllowedSl, maxAllowedSl).roundToDouble();
    if (sl >= midEntry) sl = (midEntry * 0.96).roundToDouble();

    final riskPerShare = max(1.0, midEntry - sl);
    final riskPct = (riskPerShare / midEntry) * 100.0;

    // Target Profit 1 & 2 berbasis Resistance 20H & Risk/Reward
    final minTp1 = midEntry + riskPerShare * 1.5;
    final tp1 = max(high1m, minTp1).roundToDouble();
    final tp2 = max(tp1 * 1.04, midEntry + riskPerShare * 2.5).roundToDouble();

    final reward1Pct = ((tp1 - midEntry) / midEntry) * 100.0;
    final reward2Pct = ((tp2 - midEntry) / midEntry) * 100.0;
    final rrRatio = riskPct > 0 ? reward1Pct / riskPct : 0.0;

    String aiAction;
    String aiSummary;

    if (price < 50) {
      aiAction = 'HINDARI / SPEKULASI EKSTRA';
      aiSummary =
          'Harga di bawah Rp 50 sangat sensitif (1 tick ±5–7%) dan rawan kurang likuid. Utamakan saham yang lebih likuid.';
    } else if (rsi14 >= 72) {
      aiAction = 'HINDARI KEJAR HARGA';
      aiSummary =
          'RSI ${rsi14.toStringAsFixed(1)} sudah jenuh beli. Lebih bijak tunggu koreksi sehat dekat SMA20 (Rp ${sma20.toStringAsFixed(0)}) sebelum masuk.';
    } else if (isLayakBeli && volumeRatio >= 1.5 && price >= sma20) {
      aiAction = 'BUY ON BREAKOUT';
      aiSummary =
          'Kombinasi terkuat: tren di atas SMA20 dengan lonjakan volume ${volumeRatio.toStringAsFixed(2)}x. Cicil di area entry Rp ${entryLow.toStringAsFixed(0)}–${entryHigh.toStringAsFixed(0)}, disiplin SL di Rp ${sl.toStringAsFixed(0)} dengan potensi TP1 Rp ${tp1.toStringAsFixed(0)} (R:R 1:${rrRatio.toStringAsFixed(1)}).';
    } else if (isLayakBeli && rsi14 <= 40) {
      aiAction = 'BUY ON WEAKNESS';
      aiSummary =
          'RSI rendah (${rsi14.toStringAsFixed(1)}) memberi peluang pantulan teknikal. Masuk bertahap porsi kecil dan pastikan tidak jebol support/SL Rp ${sl.toStringAsFixed(0)}.';
    } else if (isLayakBeli) {
      aiAction = 'AKUMULASI BERTAHAP';
      aiSummary =
          'Struktur cukup sehat (skor $buyScore/100) dengan tren terjaga. Bagus untuk dipantau masuk di area Rp ${entryLow.toStringAsFixed(0)}–${entryHigh.toStringAsFixed(0)} dan konfirmasi tambahan volume >1.2x.';
    } else if (buyScore >= 45 && changePct >= 0) {
      aiAction = 'PANTAU / WAIT & SEE';
      aiSummary =
          'Mulai ada tanda positif tapi belum lengkap. Tunggu penutupan kuat di atas SMA20 (Rp ${sma20.toStringAsFixed(0)}) disertai volume ramai.';
    } else {
      aiAction = 'TUNGGU KONFIRMASI';
      aiSummary =
          'Tekanan jual masih dominan atau volume sepi. Belum ideal untuk entry baru—simpan di pantauan jika tertarik menunggu pembalikan.';
    }

    return TradePlan(
      entryLow: entryLow,
      entryHigh: entryHigh,
      sl: sl,
      tp1: tp1,
      tp2: tp2,
      riskPct: riskPct,
      reward1Pct: reward1Pct,
      reward2Pct: reward2Pct,
      rrRatio: rrRatio,
      aiAction: aiAction,
      aiSummary: aiSummary,
    );
  }

  static ({
    int score,
    bool isLayakBeli,
    List<String> reasons,
    List<String> risks,
  }) _evaluateLayakBeli({
    required double price,
    required double changePct,
    required double volumeRatio,
    required double rsi14,
    required double sma20,
    required double high1m,
    required CandleData lastCandle,
  }) {
    int score = 0;
    final reasons = <String>[];
    final risks = <String>[];

    final priceOk = price >= 50;
    if (!priceOk) {
      risks.add(
        'Harga di bawah Rp 50 (1 tick sangat volatil & rawan kurang likuid).',
      );
      score -= 20;
    }

    final distSma = sma20 > 0 ? ((price - sma20) / sma20) * 100 : 0.0;
    if (price >= sma20 && distSma <= 12.0) {
      score += 25;
      reasons.add(
        'Harga di atas SMA20 (${sma20.toStringAsFixed(0)}, +${distSma.toStringAsFixed(1)}%) — tren jangka pendek positif.',
      );
    } else if (distSma > 12.0) {
      score += 12;
      risks.add(
        'Harga sudah cukup jauh di atas SMA20 (+${distSma.toStringAsFixed(1)}%), rawan pullback.',
      );
    } else if (distSma >= -3.5) {
      score += 14;
      reasons.add(
        'Harga menempel di bawah SMA20 (${sma20.toStringAsFixed(0)}) — dekat titik konfirmasi breakout.',
      );
    } else {
      risks.add(
        'Harga masih di bawah SMA20 (${distSma.toStringAsFixed(1)}%), tren masih tertekan.',
      );
    }

    if (volumeRatio >= 1.5) {
      score += 25;
      reasons.add(
        'Volume melonjak ${volumeRatio.toStringAsFixed(2)}x dari rata-rata 10 hari (akumulasi/minat beli kuat).',
      );
    } else if (volumeRatio >= 1.15) {
      score += 15;
      reasons.add(
        'Volume mulai ramai (${volumeRatio.toStringAsFixed(2)}x rata-rata 10 hari).',
      );
    } else if (volumeRatio < 0.7) {
      score -= 5;
      risks.add(
        'Volume relatif sepi (${volumeRatio.toStringAsFixed(2)}x) — pergerakan rawan tidak berkelanjutan.',
      );
    }

    if (rsi14 >= 40 && rsi14 <= 65) {
      score += 20;
      reasons.add(
        'RSI ${rsi14.toStringAsFixed(1)} berada di zona sehat (belum jenuh beli, ruang naik masih lega).',
      );
    } else if (rsi14 >= 25 && rsi14 < 40) {
      score += 15;
      reasons.add(
        'RSI ${rsi14.toStringAsFixed(1)} rendah — berpotensi memantul (rebound/buy on weakness).',
      );
    } else if (rsi14 > 65 && rsi14 <= 72) {
      score += 8;
      risks.add('RSI ${rsi14.toStringAsFixed(1)} mendekati area jenuh beli.');
    } else if (rsi14 > 72) {
      score -= 15;
      risks.add(
        'RSI ${rsi14.toStringAsFixed(1)} sudah OVERBOUGHT — hindari kejar harga tinggi.',
      );
    }

    if (changePct >= 1.0 && changePct <= 8.0) {
      score += 15;
      reasons.add(
        'Kenaikan harian terkontrol (+${changePct.toStringAsFixed(2)}%).',
      );
    } else if (changePct > 8.0) {
      score += 8;
      risks.add(
        'Sudah naik tinggi hari ini (+${changePct.toStringAsFixed(2)}%), hati-hati aksi profit taking.',
      );
    } else if (changePct <= -3.0) {
      score -= 10;
      risks.add(
        'Tekanan jual harian cukup kuat (${changePct.toStringAsFixed(2)}%).',
      );
    }

    final body = (lastCandle.close - lastCandle.open).abs();
    final lowerWick = min(lastCandle.open, lastCandle.close) - lastCandle.low;
    if (lastCandle.isBullish && lastCandle.close > lastCandle.open) {
      score += 10;
      reasons.add('Candle terakhir bullish (close lebih tinggi dari open).');
    } else if (lowerWick > body * 1.5 && body >= 0) {
      score += 8;
      reasons.add(
          'Muncul ekor bawah panjang (indikasi perlawanan beli di bawah).');
    }

    final upsidePct =
        high1m > price && price > 0 ? ((high1m - price) / price) * 100 : 0.0;
    if (upsidePct >= 5.0) {
      score += 5;
      reasons.add(
        'Jarak ke resistance 20H (Rp ${high1m.toStringAsFixed(0)}) masih sekitar +${upsidePct.toStringAsFixed(1)}%.',
      );
    }

    final clampedScore = score.clamp(0, 100);
    final layak = priceOk && clampedScore >= 60;

    return (
      score: clampedScore,
      isLayakBeli: layak,
      reasons: reasons,
      risks: risks,
    );
  }

  static Future<FundamentalData> fetchFundamental(String rawTicker) async {
    final clean = rawTicker.trim().toUpperCase().replaceAll('.JK', '');
    final uri = Uri.parse(
      'https://query1.finance.yahoo.com/v10/finance/quoteSummary/$clean.JK?modules=defaultKeyStatistics,summaryDetail,financialData',
    );

    try {
      final response = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        return FundamentalData(
          error:
              'Yahoo membatasi data fundamental langsung (HTTP ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final summary = decoded['quoteSummary'] as Map<String, dynamic>?;
      final results = summary?['result'] as List<dynamic>?;
      if (results == null || results.isEmpty) {
        return const FundamentalData(error: 'Data fundamental kosong.');
      }

      final first = results.first as Map<String, dynamic>;
      final keyStats =
          (first['defaultKeyStatistics'] as Map<String, dynamic>?) ?? {};
      final detail = (first['summaryDetail'] as Map<String, dynamic>?) ?? {};

      double? rawNum(Map<String, dynamic> map, String key) {
        final v = map[key];
        if (v is Map<String, dynamic>) {
          final r = v['raw'];
          if (r is num) return r.toDouble();
        } else if (v is num) {
          return v.toDouble();
        }
        return null;
      }

      final divRaw = rawNum(detail, 'dividendYield');
      return FundamentalData(
        marketCap: rawNum(detail, 'marketCap'),
        peTrailing: rawNum(detail, 'trailingPE'),
        pbv: rawNum(keyStats, 'priceToBook'),
        eps: rawNum(keyStats, 'trailingEps'),
        dividendYieldPct: divRaw != null ? divRaw * 100 : null,
      );
    } catch (_) {
      return const FundamentalData(
        error: 'Gagal memuat fundamental dari Yahoo Finance.',
      );
    }
  }

  static double _calculateRsi(List<double> closes, {int period = 14}) {
    if (closes.length < 3) return 50.0;
    final actualPeriod = min(period, closes.length - 1);
    double gainSum = 0;
    double lossSum = 0;

    for (int i = closes.length - actualPeriod; i < closes.length; i++) {
      final diff = closes[i] - closes[i - 1];
      if (diff >= 0) {
        gainSum += diff;
      } else {
        lossSum += diff.abs();
      }
    }

    final avgGain = gainSum / actualPeriod;
    final avgLoss = lossSum / actualPeriod;
    if (avgLoss == 0) return avgGain == 0 ? 50.0 : 100.0;
    final rs = avgGain / avgLoss;
    return 100.0 - (100.0 / (1.0 + rs));
  }

  static String _classifySignal(
    double changePct,
    double volRatio,
    double rsi14,
    double price,
    double sma20,
  ) {
    if (volRatio >= 1.5 && changePct >= 2.0) return 'BREAKOUT';
    if (rsi14 <= 32.0) return 'OVERSOLD';
    if (rsi14 >= 72.0) return 'OVERBOUGHT';
    if (changePct >= 2.5 && price >= sma20) return 'MOMENTUM';
    return 'NEUTRAL';
  }
}

class RunningTickerBar extends StatefulWidget {
  final String text;
  final Color accentColor;
  final VoidCallback? onTap;

  const RunningTickerBar({
    super.key,
    required this.text,
    required this.accentColor,
    this.onTap,
  });

  @override
  State<RunningTickerBar> createState() => _RunningTickerBarState();
}

class _RunningTickerBarState extends State<RunningTickerBar> {
  final ScrollController _controller = ScrollController();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startMarquee();
  }

  void _startMarquee() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 35), (_) {
      if (!mounted || !_controller.hasClients) return;
      final maxExtent = _controller.position.maxScrollExtent;
      if (maxExtent <= 0) return;
      final next = _controller.offset + 1.2;
      if (next >= maxExtent) {
        _controller.jumpTo(0);
      } else {
        _controller.jumpTo(next);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        height: 30,
        width: double.infinity,
        decoration: BoxDecoration(
          color: widget.accentColor.withValues(alpha: 0.14),
          border: Border(
            bottom: BorderSide(color: widget.accentColor.withValues(alpha: 0.4)),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              height: double.infinity,
              color: widget.accentColor.withValues(alpha: 0.25),
              child: const Row(
                children: [
                  Icon(Icons.notifications_active, size: 13, color: Colors.white),
                  SizedBox(width: 4),
                  Text(
                    'LIVE',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: _controller,
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(
                    child: Text(
                      '${widget.text}      •      ${widget.text}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CandlestickChartPainter extends CustomPainter {
  final List<CandleData> candles;

  CandlestickChartPainter(this.candles);

  @override
  void paint(Canvas canvas, Size size) {
    if (candles.isEmpty) return;

    const rightLabelWidth = 46.0;
    const topPad = 8.0;
    const bottomPad = 6.0;
    const gapBetweenPriceAndVol = 8.0;

    final chartWidth = size.width - rightLabelWidth;
    final priceHeight =
        (size.height - topPad - bottomPad - gapBetweenPriceAndVol) * 0.75;
    final volTop = topPad + priceHeight + gapBetweenPriceAndVol;
    final volHeight =
        (size.height - topPad - bottomPad - gapBetweenPriceAndVol) * 0.25;

    double maxPrice = candles.map((c) => c.high).reduce(max);
    double minPrice = candles.map((c) => c.low).reduce(min);
    for (final c in candles) {
      if (c.sma20 != null) {
        maxPrice = max(maxPrice, c.sma20!);
        minPrice = min(minPrice, c.sma20!);
      }
    }
    if (maxPrice == minPrice) {
      maxPrice += 1;
      minPrice -= 1;
    }
    final priceRange = maxPrice - minPrice;
    final maxVol = max(1.0, candles.map((c) => c.volume).reduce(max));

    double yForPrice(double p) =>
        topPad + (1 - ((p - minPrice) / priceRange)) * priceHeight;

    final gridPaint = Paint()
      ..color = const Color(0xFF21262D)
      ..strokeWidth = 0.8;

    for (int i = 0; i <= 2; i++) {
      final y = topPad + (priceHeight / 2) * i;
      canvas.drawLine(Offset(0, y), Offset(chartWidth, y), gridPaint);
      final labelVal = maxPrice - (priceRange / 2) * i;
      final tp = TextPainter(
        text: TextSpan(
          text: labelVal.toStringAsFixed(0),
          style: const TextStyle(color: Color(0xFF8B949E), fontSize: 9.5),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(chartWidth + 4, y - tp.height / 2));
    }

    final step = chartWidth / candles.length;
    final bodyWidth = max(2.2, step * 0.62);

    const bullColor = Color(0xFF00C896);
    const bearColor = Color(0xFFFF5C5C);
    final smaPath = Path();
    bool smaStarted = false;

    for (int i = 0; i < candles.length; i++) {
      final c = candles[i];
      final cx = i * step + step / 2;
      final color = c.isBullish ? bullColor : bearColor;

      final wickPaint = Paint()
        ..color = color
        ..strokeWidth = 1.2;

      final yHigh = yForPrice(c.high);
      final yLow = yForPrice(c.low);
      canvas.drawLine(Offset(cx, yHigh), Offset(cx, yLow), wickPaint);

      final yOpen = yForPrice(c.open);
      final yClose = yForPrice(c.close);
      final rectTop = min(yOpen, yClose);
      final rectHeight = max(1.6, (yClose - yOpen).abs());

      final bodyPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;
      canvas.drawRect(
        Rect.fromLTWH(cx - bodyWidth / 2, rectTop, bodyWidth, rectHeight),
        bodyPaint,
      );

      final vh = (c.volume / maxVol) * volHeight;
      final volPaint = Paint()
        ..color = color.withValues(alpha: 0.45)
        ..style = PaintingStyle.fill;
      canvas.drawRect(
        Rect.fromLTWH(
          cx - bodyWidth / 2,
          volTop + volHeight - vh,
          bodyWidth,
          max(1.0, vh),
        ),
        volPaint,
      );

      if (c.sma20 != null) {
        final sy = yForPrice(c.sma20!);
        if (!smaStarted) {
          smaPath.moveTo(cx, sy);
          smaStarted = true;
        } else {
          smaPath.lineTo(cx, sy);
        }
      }
    }

    if (smaStarted) {
      final smaPaint = Paint()
        ..color = const Color(0xFFF59E0B)
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke;
      canvas.drawPath(smaPath, smaPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CandlestickChartPainter oldDelegate) =>
      oldDelegate.candles != candles;
}

class ScannerHomePage extends StatefulWidget {
  const ScannerHomePage({super.key});

  @override
  State<ScannerHomePage> createState() => _ScannerHomePageState();
}

class _ScannerHomePageState extends State<ScannerHomePage> {
  static const _prefsWatchlistKey = 'saved_watchlist_prices_v1';

  final List<String> _scanUniverse = [
    'BBCA', 'BBRI', 'BMRI', 'BBNI', 'TLKM',
    'ASII', 'ICBP', 'INDF', 'UNVR', 'ADRO',
    'ANTM', 'BRPT', 'AMRT', 'KLBF', 'PGAS',
    'PTBA', 'CPIN', 'MDKA', 'TPIA', 'GOTO',
  ];

  final List<String> _filters = [
    'SEMUA',
    'LAYAK BELI',
    'SEARAH',
    'WATCHLIST',
    'BREAKOUT',
    'OVERSOLD',
    'MOMENTUM',
    'OVERBOUGHT'
  ];

  // Menyimpan ticker -> harga saat pertama kali disimpan ke Watchlist
  final Map<String, double> _savedWatchlist = {};
  final Map<String, double> _lastSeenPrices = {};
  final Set<String> _expandedTickers = {};
  final Map<String, FundamentalData> _fundamentals = {};
  final Set<String> _loadingFundamentals = {};

  String _selectedFilter = 'LAYAK BELI';
  String _searchQuery = '';
  String _sortBy = 'score';
  bool _isLoading = false;
  bool _hasScannedOnce = false;
  bool _autoMonitor = true;
  Timer? _monitorTimer;
  String? _topAlertMessage;
  Timer? _alertDismissTimer;

  int _scanRunId = 0;
  int _scanDone = 0;
  int _scanTotal = 0;
  String? _lastErrorSummary;
  DateTime? _lastUpdated;
  List<StockScanResult> _results = [];

  @override
  void initState() {
    super.initState();
    _initAndScan();
    _startAutoMonitor();
    FlutterForegroundTask.addTaskDataCallback(_onTaskData);
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoStandby());
  }

  // Standby menyala sendiri, kecuali pengguna pernah mematikannya.
  Future<void> _autoStandby() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    if (!mounted) return;
    if (prefs.getBool('standby_wanted') ?? true) {
      await _setStandby(true);
    } else {
      await _refreshStandby();
    }
  }

  Set<String> _aligned = {};
  bool _checkingMtf = false;
  String _mtfStatus = 'Belum dicek';

  Future<void> _checkMtf() async {
    if (_checkingMtf) return;
    _checkingMtf = true;
    final tickers = {..._savedWatchlist.keys, ..._scanUniverse}.toList();
    final found = <String>{};
    var failed = 0;
    for (var i = 0; i < tickers.length; i++) {
      if (!mounted) return;
      setState(() => _mtfStatus = 'Mengecek ${i + 1}/${tickers.length}...');
      final ok = await MtfService.isAligned(tickers[i]);
      if (ok == null) failed++;
      if (ok == true) found.add(tickers[i]);
    }
    _checkingMtf = false;
    if (!mounted) return;
    final now = TimeOfDay.now();
    setState(() {
      _aligned = found;
      _mtfStatus =
          '${found.length} searah naik · dicek ${now.hour.toString().padLeft(2, '0')}.${now.minute.toString().padLeft(2, '0')}'
          '${failed > 0 ? ' · $failed gagal' : ''}';
    });
  }

  bool _standby = false;
  bool _standbyBusy = false;

  void _onTaskData(Object data) {
    if (!mounted) return;
    if (data == 'stopped') setState(() => _standby = false);
    if (data is List) {
      setState(() {
        _aligned = data.cast<String>().toSet();
        _mtfStatus = '${_aligned.length} searah naik · dari scan standby';
      });
    }
  }

  Future<void> _refreshStandby() async {
    final running = await FlutterForegroundTask.isRunningService;
    if (mounted) setState(() => _standby = running);
  }

  Future<void> _setStandby(bool on) async {
    if (_standbyBusy) return;
    setState(() => _standbyBusy = true);
    String message;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('standby_wanted', on);
      if (on) {
        await Standby.saveUniverse(_scanUniverse);
        message = await Standby.start() ??
            'Standby aktif. Scan tiap 5 menit pada jam bursa.';
      } else {
        await Standby.stop();
        message = 'Standby dimatikan.';
      }
    } catch (e) {
      message = 'Standby gagal: $e';
    }
    await _refreshStandby();
    if (!mounted) return;
    setState(() => _standbyBusy = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _initAndScan() async {
    await _loadSavedWatchlist();
    final savedUniverse = await Standby.loadUniverse();
    if (!mounted) return;
    if (savedUniverse.isNotEmpty) {
      _scanUniverse
        ..clear()
        ..addAll(savedUniverse);
    }
    final all = {..._savedWatchlist.keys, ..._scanUniverse}.toList();
    await _scanTickers(all, replaceAll: true);
  }

  Future<void> _loadSavedWatchlist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsWatchlistKey);
      if (raw != null && raw.isNotEmpty) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        setState(() {
          _savedWatchlist.clear();
          map.forEach((k, v) {
            if (v is num) _savedWatchlist[k] = v.toDouble();
          });
        });
      }
    } catch (_) {}
  }

  Future<void> _persistWatchlist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsWatchlistKey, jsonEncode(_savedWatchlist));
    } catch (_) {}
  }

  void _startAutoMonitor() {
    _monitorTimer?.cancel();
    _monitorTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!mounted || !_autoMonitor || _isLoading) return;
      if (_savedWatchlist.isNotEmpty) {
        _scanTickers(_savedWatchlist.keys.toList(),
            replaceAll: false, silentWatchlistCheck: true);
      }
    });
  }

  void _showTopAlert(String msg) {
    _alertDismissTimer?.cancel();
    setState(() => _topAlertMessage = msg);
    _alertDismissTimer = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _topAlertMessage = null);
    });
  }

  @override
  void dispose() {
    FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
    _monitorTimer?.cancel();
    _alertDismissTimer?.cancel();
    super.dispose();
  }

  Future<void> _toggleWatchlist(StockScanResult stock) async {
    setState(() {
      if (_savedWatchlist.containsKey(stock.ticker)) {
        _savedWatchlist.remove(stock.ticker);
      } else {
        _savedWatchlist[stock.ticker] = stock.price;
      }
    });
    await _persistWatchlist();
    if (!mounted) return;
    final saved = _savedWatchlist.containsKey(stock.ticker);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? '⭐ ${stock.ticker} disimpan ke Watchlist (harga awal Rp ${stock.price.toStringAsFixed(0)}).'
              : '${stock.ticker} dihapus dari Watchlist.',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _scanTickers(
    List<String> tickers, {
    bool replaceAll = false,
    bool silentWatchlistCheck = false,
  }) async {
    if (tickers.isEmpty) return;

    final currentRun = ++_scanRunId;
    if (!silentWatchlistCheck) {
      setState(() {
        _isLoading = true;
        _scanDone = 0;
        _scanTotal = tickers.length;
        if (replaceAll) _lastErrorSummary = null;
      });
    }

    final fetched = <StockScanResult>[];
    final failed = <String, String>{};
    final risingAlerts = <String>[];

    for (int i = 0; i < tickers.length; i += 2) {
      if (!mounted || currentRun != _scanRunId) return;

      final batch = tickers.sublist(i, min(i + 2, tickers.length));
      final outcomes = await Future.wait(
        batch.map(
            (t) async => MapEntry(t, await YahooFinanceService.fetchStock(t))),
      );

      if (!mounted || currentRun != _scanRunId) return;

      for (final entry in outcomes) {
        final s = entry.value.stock;
        if (s != null) {
          // Deteksi kenaikan harga saham Watchlist
          final prevSeen = _lastSeenPrices[s.ticker];
          if (_savedWatchlist.containsKey(s.ticker) &&
              prevSeen != null &&
              s.price > prevSeen) {
            final pct = ((s.price - prevSeen) / prevSeen) * 100;
            risingAlerts.add(
                '${s.ticker} naik ke Rp ${s.price.toStringAsFixed(0)} (+${pct.toStringAsFixed(2)}%)');
          }
          _lastSeenPrices[s.ticker] = s.price;
          fetched.add(s);
        } else {
          failed[entry.key] = entry.value.error ?? 'Error';
        }
      }

      setState(() {
        _scanDone = min(i + batch.length, tickers.length);
        if (replaceAll) {
          _results = List.from(fetched);
        } else {
          final byTicker = {for (final r in _results) r.ticker: r};
          for (final r in fetched) {
            byTicker[r.ticker] = r;
          }
          _results = byTicker.values.toList();
        }
      });

      if (i + 2 < tickers.length) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }

    if (!mounted || currentRun != _scanRunId) return;

    String? errorSummary;
    if (failed.isNotEmpty && !silentWatchlistCheck) {
      final sampleReason = failed.values.first;
      final sampleTickers = failed.keys.take(4).join(', ');
      final extra = failed.length > 4 ? ' (+${failed.length - 4})' : '';
      errorSummary = 'Gagal: $sampleTickers$extra — $sampleReason';
    }

    setState(() {
      _hasScannedOnce = true;
      _lastUpdated = DateTime.now();
      if (!silentWatchlistCheck) {
        _lastErrorSummary = errorSummary;
        _isLoading = false;
      }
    });

    if (risingAlerts.isNotEmpty) {
      _showTopAlert('Harga Watchlist NAIK: ${risingAlerts.join(' · ')}');
    }

    if (!silentWatchlistCheck) {
      if (errorSummary != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorSummary),
            duration: const Duration(seconds: 5),
          ),
        );
      } else if (!replaceAll && fetched.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${fetched.length} saham berhasil di-scan!'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  String _buildRunningTickerText() {
    final watchStocks =
        _results.where((s) => _savedWatchlist.containsKey(s.ticker)).toList();

    if (watchStocks.isEmpty) {
      return 'Ketuk ⭐ di saham LAYAK BELI untuk menyimpannya ke Watchlist & pantau kenaikan harga di sini';
    }

    final gainers = watchStocks.where((s) {
      final base = _savedWatchlist[s.ticker] ?? s.prevClose;
      return s.changePct > 0 || s.price > base;
    }).toList();

    final sourceList = gainers.isNotEmpty ? gainers : watchStocks;
    return sourceList.map((s) {
      final base = _savedWatchlist[s.ticker] ?? s.price;
      final diffFromSaved = base > 0 ? ((s.price - base) / base) * 100 : 0.0;
      final arrow = s.changePct >= 0 ? '▲' : '▼';
      final savedTag = diffFromSaved != 0
          ? ' (dr simpan ${diffFromSaved >= 0 ? '+' : ''}${diffFromSaved.toStringAsFixed(1)}%)'
          : '';
      return '$arrow ${s.ticker} Rp ${s.price.toStringAsFixed(0)} (${s.changePct >= 0 ? '+' : ''}${s.changePct.toStringAsFixed(2)}%)$savedTag';
    }).join('   ·   ');
  }

  Future<void> _loadFundamental(String ticker) async {
    if (_loadingFundamentals.contains(ticker)) return;
    setState(() => _loadingFundamentals.add(ticker));
    final data = await YahooFinanceService.fetchFundamental(ticker);
    if (!mounted) return;
    setState(() {
      _fundamentals[ticker] = data;
      _loadingFundamentals.remove(ticker);
    });
  }

  void _toggleExpand(String ticker) {
    setState(() {
      if (_expandedTickers.contains(ticker)) {
        _expandedTickers.remove(ticker);
      } else {
        _expandedTickers.add(ticker);
      }
    });
  }

  void _toggleExpandAll(List<StockScanResult> visibleItems) {
    setState(() {
      final allExpanded = visibleItems.isNotEmpty &&
          visibleItems.every((e) => _expandedTickers.contains(e.ticker));
      if (allExpanded) {
        _expandedTickers.clear();
      } else {
        for (final e in visibleItems) {
          _expandedTickers.add(e.ticker);
        }
      }
    });
  }

  List<String> _parseTickers(String raw) {
    return raw
        .toUpperCase()
        .split(RegExp(r'[\s,;]+'))
        .map((e) => e.trim().replaceAll('.JK', ''))
        .where((e) => RegExp(r'^[A-Z0-9]{2,6}$').hasMatch(e))
        .toSet()
        .toList();
  }

  void _showAddTickerDialog() {
    final controller = TextEditingController();
    bool replaceUniverse = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Input Kode Saham IDX'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                textCapitalization: TextCapitalization.characters,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'Pisahkan dengan koma/spasi\nContoh: BRIS, BUKA, ITMG',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: replaceUniverse,
                onChanged: (v) =>
                    setDialogState(() => replaceUniverse = v ?? false),
                title: const Text(
                  'Ganti daftar scan saat ini dengan input ini',
                  style: TextStyle(fontSize: 13),
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final codes = _parseTickers(controller.text);
                Navigator.pop(ctx);
                if (codes.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content:
                          Text('Masukkan kode saham valid (contoh: BRIS, ITMG).'),
                    ),
                  );
                  return;
                }
                setState(() {
                  if (replaceUniverse) {
                    _scanUniverse
                      ..clear()
                      ..addAll(codes);
                    _results = [];
                    _expandedTickers.clear();
                  } else {
                    for (final code in codes.reversed) {
                      if (!_scanUniverse.contains(code)) {
                        _scanUniverse.insert(0, code);
                      }
                    }
                  }
                  _selectedFilter = 'SEMUA';
                  _searchQuery = '';
                });
                Standby.saveUniverse(_scanUniverse);
                _scanTickers(codes, replaceAll: replaceUniverse);
              },
              child: const Text('Scan Sekarang'),
            ),
          ],
        ),
      ),
    );
  }

  List<StockScanResult> get _filteredResults {
    final list = _results.where((s) {
      final matchesFilter = _selectedFilter == 'SEMUA'
          ? true
          : _selectedFilter == 'SEARAH'
              ? _aligned.contains(s.ticker)
          : _selectedFilter == 'LAYAK BELI'
              ? s.isLayakBeli
              : _selectedFilter == 'WATCHLIST'
                  ? _savedWatchlist.containsKey(s.ticker)
                  : s.signal == _selectedFilter;
      final matchesSearch =
          _searchQuery.isEmpty || s.ticker.contains(_searchQuery.toUpperCase());
      return matchesFilter && matchesSearch;
    }).toList();

    list.sort((a, b) {
      switch (_sortBy) {
        case 'score':
          return b.buyScore.compareTo(a.buyScore);
        case 'volume':
          return b.volumeRatio.compareTo(a.volumeRatio);
        case 'rsi':
          return a.rsi14.compareTo(b.rsi14);
        default:
          return b.changePct.compareTo(a.changePct);
      }
    });
    return list;
  }

  Color _signalColor(String signal) {
    switch (signal) {
      case 'BREAKOUT':
        return const Color(0xFF00C896);
      case 'OVERSOLD':
        return const Color(0xFF38BDF8);
      case 'MOMENTUM':
        return const Color(0xFFA78BFA);
      case 'OVERBOUGHT':
        return const Color(0xFFF59E0B);
      default:
        return const Color(0xFF8B949E);
    }
  }

  Color _scoreColor(int score) {
    if (score >= 70) return const Color(0xFF00C896);
    if (score >= 60) return const Color(0xFF38BDF8);
    if (score >= 40) return const Color(0xFFF59E0B);
    return const Color(0xFFFF5C5C);
  }

  String _formatNumber(double val) {
    if (val >= 1e12) return '${(val / 1e12).toStringAsFixed(2)}T';
    if (val >= 1e9) return '${(val / 1e9).toStringAsFixed(2)}B';
    if (val >= 1e6) return '${(val / 1e6).toStringAsFixed(2)}M';
    if (val >= 1e3) return '${(val / 1e3).toStringAsFixed(1)}K';
    return val.toStringAsFixed(0);
  }

  Widget _miniMetric(String label, String value, {Color? valueColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF0D1117),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF21262D)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 10, color: Color(0xFF8B949E)),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: valueColor ?? Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedPanel(StockScanResult s) {
    final dist = s.distSma20Pct;
    final fund = _fundamentals[s.ticker];
    final isLoadingFund = _loadingFundamentals.contains(s.ticker);
    final p = s.plan;
    final savedPrice = _savedWatchlist[s.ticker];

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.only(top: 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFF21262D))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (s.companyName.isNotEmpty && s.companyName != s.ticker) ...[
            Text(
              s.companyName,
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFFC9D1D9),
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
          ],
          if (savedPrice != null) ...[
            Text(
              'Disimpan di Watchlist pada Rp ${savedPrice.toStringAsFixed(0)} (${(((s.price - savedPrice) / savedPrice) * 100) >= 0 ? '+' : ''}${(((s.price - savedPrice) / savedPrice) * 100).toStringAsFixed(2)}%)',
              style: const TextStyle(
                fontSize: 11,
                color: Color(0xFFF59E0B),
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
          ],

          // Kotak Saran AI
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF1F2937).withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: const Color(0xFF38BDF8).withValues(alpha: 0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_awesome,
                        size: 14, color: Color(0xFF38BDF8)),
                    const SizedBox(width: 6),
                    Text(
                      'Saran AI: ${p.aiAction}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF38BDF8),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  p.aiSummary,
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: Color(0xFFE6EDF3),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Rencana Entry, TP, SL
          const Text(
            'Rencana Trading (Estimasi Teknikal)',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Color(0xFF00C896),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _miniMetric(
                'ENTRY',
                '${p.entryLow.toStringAsFixed(0)} - ${p.entryHigh.toStringAsFixed(0)}',
                valueColor: const Color(0xFF38BDF8),
              ),
              _miniMetric(
                'TP 1 (+${p.reward1Pct.toStringAsFixed(1)}%)',
                'Rp ${p.tp1.toStringAsFixed(0)}',
                valueColor: const Color(0xFF00C896),
              ),
              _miniMetric(
                'TP 2 (+${p.reward2Pct.toStringAsFixed(1)}%)',
                'Rp ${p.tp2.toStringAsFixed(0)}',
                valueColor: const Color(0xFF00C896),
              ),
              _miniMetric(
                'SL (-${p.riskPct.toStringAsFixed(1)}%)',
                'Rp ${p.sl.toStringAsFixed(0)}',
                valueColor: const Color(0xFFFF5C5C),
              ),
              _miniMetric(
                'R:R',
                '1 : ${p.rrRatio.toStringAsFixed(1)}',
                valueColor:
                    p.rrRatio >= 1.5 ? const Color(0xFF00C896) : const Color(0xFFF59E0B),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Grafik Candlestick
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(8, 8, 4, 6),
            decoration: BoxDecoration(
              color: const Color(0xFF0D1117),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF21262D)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Candle ${s.candles.length}H + Volume',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFC9D1D9),
                      ),
                    ),
                    const Row(
                      children: [
                        Icon(Icons.horizontal_rule,
                            size: 14, color: Color(0xFFF59E0B)),
                        SizedBox(width: 2),
                        Text(
                          'SMA20',
                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFFF59E0B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 155,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: CandlestickChartPainter(s.candles),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Alasan Layak Beli & Catatan Risiko
          Row(
            children: [
              const Text(
                'Alasan Analisis & Risiko',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF00C896),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: _scoreColor(s.buyScore).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  'Skor ${s.buyScore}/100',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: _scoreColor(s.buyScore),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (s.buyReasons.isEmpty)
            const Text(
              '• Belum ada sinyal beli yang kuat.',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF8B949E)),
            ),
          for (final r in s.buyReasons)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('✓ ',
                      style: TextStyle(
                          color: Color(0xFF00C896),
                          fontWeight: FontWeight.bold,
                          fontSize: 12)),
                  Expanded(
                    child: Text(
                      r,
                      style: const TextStyle(
                          fontSize: 11.5, color: Color(0xFFC9D1D9)),
                    ),
                  ),
                ],
              ),
            ),
          for (final w in s.riskNotes)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('! ',
                      style: TextStyle(
                          color: Color(0xFFF59E0B),
                          fontWeight: FontWeight.bold,
                          fontSize: 12)),
                  Expanded(
                    child: Text(
                      w,
                      style: const TextStyle(
                          fontSize: 11.5, color: Color(0xFFF59E0B)),
                    ),
                  ),
                ],
              ),
            ),

          const SizedBox(height: 10),

          const Text(
            'Indikator Teknikal',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Color(0xFFA78BFA),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _miniMetric('Prev Close', 'Rp ${s.prevClose.toStringAsFixed(0)}'),
              _miniMetric('Volume', _formatNumber(s.volume)),
              _miniMetric('Avg Vol 10D', _formatNumber(s.avgVolume10)),
              _miniMetric(
                'Vol Ratio',
                '${s.volumeRatio.toStringAsFixed(2)}x',
                valueColor:
                    s.volumeRatio >= 1.5 ? const Color(0xFF00C896) : null,
              ),
              _miniMetric(
                'RSI (14)',
                s.rsi14.toStringAsFixed(1),
                valueColor: s.rsi14 <= 32
                    ? const Color(0xFF38BDF8)
                    : s.rsi14 >= 72
                        ? const Color(0xFFF59E0B)
                        : null,
              ),
              _miniMetric(
                'vs SMA20',
                '${dist >= 0 ? '+' : ''}${dist.toStringAsFixed(1)}%',
                valueColor: dist >= 0
                    ? const Color(0xFF00C896)
                    : const Color(0xFFFF5C5C),
              ),
              _miniMetric(
                'Range 20H',
                '${s.low1m.toStringAsFixed(0)} - ${s.high1m.toStringAsFixed(0)}',
              ),
              if (s.high52w != null && s.low52w != null)
                _miniMetric(
                  'Range 52W',
                  '${s.low52w!.toStringAsFixed(0)} - ${s.high52w!.toStringAsFixed(0)}',
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Fundamental',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF38BDF8),
                ),
              ),
              if (fund == null && !isLoadingFund)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => _loadFundamental(s.ticker),
                  icon: const Icon(Icons.download, size: 14),
                  label: const Text('Muat Fundamental',
                      style: TextStyle(fontSize: 11)),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (isLoadingFund)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (fund != null && fund.error != null)
            Text(
              fund.error!,
              style: const TextStyle(fontSize: 11, color: Color(0xFFF59E0B)),
            )
          else if (fund != null)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _miniMetric(
                  'Market Cap',
                  fund.marketCap != null
                      ? 'Rp ${_formatNumber(fund.marketCap!)}'
                      : '-',
                ),
                _miniMetric(
                  'P/E (TTM)',
                  fund.peTrailing != null
                      ? '${fund.peTrailing!.toStringAsFixed(2)}x'
                      : '-',
                ),
                _miniMetric(
                  'PBV',
                  fund.pbv != null ? '${fund.pbv!.toStringAsFixed(2)}x' : '-',
                ),
                _miniMetric(
                  'EPS',
                  fund.eps != null ? fund.eps!.toStringAsFixed(1) : '-',
                ),
                _miniMetric(
                  'Div Yield',
                  fund.dividendYieldPct != null
                      ? '${fund.dividendYieldPct!.toStringAsFixed(2)}%'
                      : '-',
                ),
              ],
            )
          else
            const Text(
              'Ketuk "Muat Fundamental" untuk coba tarik P/E, PBV, EPS, dan Market Cap.',
              style: TextStyle(fontSize: 11, color: Color(0xFF8B949E)),
            ),
          const SizedBox(height: 8),
          const Text(
            'Catatan: Entry/TP/SL & Saran AI dihitung otomatis dari indikator teknikal sebagai alat bantu screening, bukan nasihat investasi resmi.',
            style: TextStyle(fontSize: 10, color: Color(0xFF6E7681)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    if (_isLoading && _results.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 90),
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'Memindai $_scanDone/$_scanTotal saham dari Yahoo Finance...',
              style: const TextStyle(color: Color(0xFF8B949E)),
            ),
          ),
        ],
      );
    }

    if (_hasScannedOnce && _results.isEmpty) {
      return ListView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        children: [
          const SizedBox(height: 80),
          const Icon(Icons.cloud_off, size: 48, color: Color(0xFFF59E0B)),
          const SizedBox(height: 14),
          const Text(
            'Data saham belum berhasil diambil',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            _lastErrorSummary ?? 'Periksa koneksi internet HP Anda.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF8B949E), fontSize: 13),
          ),
          const SizedBox(height: 18),
          Center(
            child: FilledButton.icon(
              onPressed: () {
                final all = {..._savedWatchlist.keys, ..._scanUniverse}.toList();
                _scanTickers(all, replaceAll: true);
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Coba Scan Lagi'),
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      children: [
        const SizedBox(height: 100),
        Center(
          child: Text(
            _selectedFilter == 'WATCHLIST'
                ? 'Watchlist masih kosong.\nKetuk ikon bintang ⭐ pada saham LAYAK BELI untuk menyimpannya di sini.'
                : _selectedFilter == 'LAYAK BELI'
                    ? 'Belum ada saham yang memenuhi skor LAYAK BELI (≥ 60 & harga ≥ Rp 50).'
                    : 'Tidak ada saham yang cocok dengan filter ini.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF8B949E)),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredResults;
    final layakCount = _results.where((e) => e.isLayakBeli).length;
    final watchCount = _savedWatchlist.length;
    final allExpanded = items.isNotEmpty &&
        items.every((e) => _expandedTickers.contains(e.ticker));

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D1117),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('IDX Scanner v1.5',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(
              _isLoading
                  ? 'Memindai $_scanDone/$_scanTotal emiten...'
                  : _lastUpdated != null
                      ? 'Update: ${_lastUpdated!.hour.toString().padLeft(2, '0')}:${_lastUpdated!.minute.toString().padLeft(2, '0')} · $layakCount layak · $watchCount ⭐'
                      : 'Siap memindai Yahoo Finance',
              style: const TextStyle(fontSize: 11, color: Color(0xFF8B949E)),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(
              _autoMonitor ? Icons.notifications_active : Icons.notifications_off,
              color: _autoMonitor ? const Color(0xFF00C896) : null,
            ),
            tooltip: _autoMonitor
                ? 'Auto-Pantau Watchlist: AKTIF (60 dtk)'
                : 'Auto-Pantau Watchlist: MATI',
            onPressed: () {
              setState(() => _autoMonitor = !_autoMonitor);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(_autoMonitor
                      ? 'Auto-Pantau Watchlist aktif (tiap 60 detik).'
                      : 'Auto-Pantau Watchlist dimatikan.'),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
          ),
          IconButton(
            icon: Icon(allExpanded ? Icons.unfold_less : Icons.unfold_more),
            onPressed: items.isEmpty ? null : () => _toggleExpandAll(items),
            tooltip: allExpanded
                ? 'Sembunyikan Semua Detail'
                : 'Tampilkan Semua Detail',
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.sort),
            tooltip: 'Urutkan',
            onSelected: (val) => setState(() => _sortBy = val),
            itemBuilder: (_) => const [
              PopupMenuItem(
                  value: 'score', child: Text('Urutkan: Skor Layak Beli')),
              PopupMenuItem(
                  value: 'change', child: Text('Urutkan: % Change Tertinggi')),
              PopupMenuItem(
                  value: 'volume', child: Text('Urutkan: Volume Spike')),
              PopupMenuItem(value: 'rsi', child: Text('Urutkan: RSI Terendah')),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              final all = {..._savedWatchlist.keys, ..._scanUniverse}.toList();
              _scanTickers(all, replaceAll: true);
            },
            tooltip: 'Scan Ulang',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddTickerDialog,
        icon: const Icon(Icons.add),
        label: const Text('Ticker'),
      ),
      body: Column(
        children: [
          // Running notification ticker di bagian paling atas layar
          RunningTickerBar(
            text: _buildRunningTickerText(),
            accentColor: _savedWatchlist.isNotEmpty
                ? const Color(0xFF00C896)
                : const Color(0xFFF59E0B),
            onTap: () => setState(() => _selectedFilter = 'WATCHLIST'),
          ),

          SwitchListTile(
            dense: true,
            title: const Text('Standby notifikasi'),
            subtitle: Text(_standby
                ? 'Aktif, tetap memantau saat aplikasi ditutup'
                : 'Mati'),
            value: _standby,
            onChanged: _standbyBusy ? null : _setStandby,
          ),

          // Notifikasi heads-up sementara saat ada saham Watchlist naik
          if (_topAlertMessage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              color: const Color(0xFF00C896),
              child: Row(
                children: [
                  const Icon(Icons.trending_up, size: 18, color: Colors.black),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _topAlertMessage!,
                      style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => setState(() => _topAlertMessage = null),
                    child: const Icon(Icons.close, size: 16, color: Colors.black),
                  ),
                ],
              ),
            ),

          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: TextField(
              onChanged: (val) => setState(() => _searchQuery = val),
              decoration: InputDecoration(
                hintText: 'Cari kode saham (contoh: BBCA)...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: const Color(0xFF161B22),
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFF21262D)),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              scrollDirection: Axis.horizontal,
              itemCount: _filters.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final f = _filters[idx];
                final selected = _selectedFilter == f;
                final label = f == 'LAYAK BELI'
                    ? 'LAYAK BELI ($layakCount)'
                    : f == 'WATCHLIST'
                        ? '⭐ WATCHLIST ($watchCount)'
                        : f;
                return ChoiceChip(
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  selected: selected,
                  selectedColor: f == 'LAYAK BELI'
                      ? const Color(0xFF00C896).withValues(alpha: 0.25)
                      : f == 'WATCHLIST'
                          ? const Color(0xFFF59E0B).withValues(alpha: 0.25)
                          : null,
                  onSelected: (_) {
                    setState(() => _selectedFilter = f);
                    if (f == 'SEARAH') _checkMtf();
                  },
                );
              },
            ),
          ),
          if (_selectedFilter == 'SEARAH')
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '5m · 15m · 30m · 1J · 4J · Harian\n$_mtfStatus',
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFF8B949E)),
                    ),
                  ),
                  TextButton(
                      onPressed: _checkMtf, child: const Text('Cek ulang')),
                ],
              ),
            ),
          if (_isLoading)
            LinearProgressIndicator(
              minHeight: 2,
              value: _scanTotal > 0 ? _scanDone / _scanTotal : null,
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () {
                final all = {..._savedWatchlist.keys, ..._scanUniverse}.toList();
                return _scanTickers(all, replaceAll: true);
              },
              child: items.isEmpty
                  ? _buildEmptyState()
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                      itemCount: items.length,
                      itemBuilder: (_, idx) {
                        final s = items[idx];
                        final isUp = s.changePct >= 0;
                        final sigColor = _signalColor(s.signal);
                        final isStarred = _savedWatchlist.containsKey(s.ticker);
                        final isExpanded = _expandedTickers.contains(s.ticker) ||
                            (_selectedFilter == 'LAYAK BELI' && idx == 0);
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _toggleExpand(s.ticker),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  s.ticker,
                                                  style: const TextStyle(
                                                    fontSize: 17,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: sigColor.withValues(
                                                        alpha: 0.16),
                                                    borderRadius:
                                                        BorderRadius.circular(6),
                                                    border: Border.all(
                                                        color: sigColor
                                                            .withValues(
                                                                alpha: 0.7)),
                                                  ),
                                                  child: Text(
                                                    s.signal,
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: sigColor,
                                                    ),
                                                  ),
                                                ),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: _scoreColor(s.buyScore)
                                                        .withValues(alpha: 0.16),
                                                    borderRadius:
                                                        BorderRadius.circular(6),
                                                  ),
                                                  child: Text(
                                                    'Skor ${s.buyScore}',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color:
                                                          _scoreColor(s.buyScore),
                                                    ),
                                                  ),
                                                ),
                                                Icon(
                                                  isExpanded
                                                      ? Icons.expand_less
                                                      : Icons.expand_more,
                                                  size: 18,
                                                  color:
                                                      const Color(0xFF8B949E),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              'Vol: ${s.volumeRatio.toStringAsFixed(2)}x  ·  RSI: ${s.rsi14.toStringAsFixed(1)}  ·  TP1: ${s.plan.tp1.toStringAsFixed(0)}  ·  SL: ${s.plan.sl.toStringAsFixed(0)}',
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                color: Color(0xFF8B949E),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              Text(
                                                'Rp ${s.price.toStringAsFixed(0)}',
                                                style: const TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                '${isUp ? '+' : ''}${s.changePct.toStringAsFixed(2)}%',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: isUp
                                                      ? const Color(0xFF00C896)
                                                      : const Color(0xFFFF5C5C),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(width: 4),
                                          IconButton(
                                            constraints: const BoxConstraints(),
                                            padding: const EdgeInsets.all(6),
                                            onPressed: () => _toggleWatchlist(s),
                                            icon: Icon(
                                              isStarred
                                                  ? Icons.star
                                                  : Icons.star_border,
                                              color: isStarred
                                                  ? const Color(0xFFF59E0B)
                                                  : const Color(0xFF8B949E),
                                            ),
                                            tooltip: isStarred
                                                ? 'Hapus dari Watchlist'
                                                : 'Simpan ke Watchlist',
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  AnimatedCrossFade(
                                    firstChild: const SizedBox.shrink(),
                                    secondChild: _buildExpandedPanel(s),
                                    crossFadeState: isExpanded
                                        ? CrossFadeState.showSecond
                                        : CrossFadeState.showFirst,
                                    duration: const Duration(milliseconds: 200),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}


// ===================== MODE STANDBY =====================

const _universeKey = 'standby_universe';
const _stateKey = 'standby_alert_state';
const _defaultUniverse = [
  'BBCA', 'BBRI', 'BMRI', 'BBNI', 'TLKM', 'ASII', 'ICBP', 'INDF', 'UNVR',
  'ADRO', 'ANTM', 'BRPT', 'AMRT', 'KLBF', 'PGAS', 'PTBA', 'CPIN', 'MDKA',
  'TPIA', 'GOTO',
];

@pragma('vm:entry-point')
void standbyCallback() {
  FlutterForegroundTask.setTaskHandler(ScanTaskHandler());
}

class Standby {
  static void init() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'standby_service',
        channelName: 'Scanner standby',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(5 * 60 * 1000),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: true,
        stopWithTask: false,
      ),
    );
  }

  static Future<List<String>> loadUniverse() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs.getStringList(_universeKey) ?? [];
  }

  static Future<void> saveUniverse(List<String> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_universeKey, List.of(list));
  }

  /// Mengembalikan pesan jika ada masalah, null jika berhasil.
  static Future<String?> start() async {
    var permission = await FlutterForegroundTask.checkNotificationPermission();
    if (permission != NotificationPermission.granted) {
      permission = await FlutterForegroundTask.requestNotificationPermission();
    }
    if (permission != NotificationPermission.granted) {
      return 'Izin notifikasi ditolak. Aktifkan lewat Pengaturan HP.';
    }
    if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
    if (await FlutterForegroundTask.isRunningService) return null;
    final result = await FlutterForegroundTask.startService(
      serviceId: 256,
      serviceTypes: [ForegroundServiceTypes.specialUse],
      notificationTitle: 'IDX Scanner standby',
      notificationText: 'Menyiapkan scan...',
      notificationButtons: const [
        NotificationButton(id: 'scan', text: 'Scan sekarang'),
        NotificationButton(id: 'stop', text: 'Matikan'),
      ],
      callback: standbyCallback,
    );
    if (result is ServiceRequestFailure) {
      return 'Standby gagal: ${result.error}';
    }
    return null;
  }

  static Future<void> stop() async {
    await FlutterForegroundTask.stopService();
  }
}

class ScanTaskHandler extends TaskHandler {
  final _notifications = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _scanning = false;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    await _notifications.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    _ready = true;
    _scan(force: true);
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    _scan();
  }

  @override
  void onNotificationButtonPressed(String id) {
    if (id == 'scan') _scan(force: true);
    if (id == 'stop') _stopByUser();
  }

  Future<void> _stopByUser() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('standby_wanted', false);
    await FlutterForegroundTask.stopService();
  }

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp();
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    FlutterForegroundTask.sendDataToMain('stopped');
  }

  // Jam bursa (perkiraan): Senin-Jumat 09.00-16.15 WIB. Libur bursa tidak dicek.
  bool _marketOpen(DateTime wib) {
    final minutes = wib.hour * 60 + wib.minute;
    return wib.weekday <= DateTime.friday &&
        minutes >= 9 * 60 &&
        minutes <= 16 * 60 + 15;
  }

  String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}.${t.minute.toString().padLeft(2, '0')}';

  Future<void> _scan({bool force = false}) async {
    if (!_ready || _scanning) return;
    final wib = DateTime.now().toUtc().add(const Duration(hours: 7));
    if (!force && !_marketOpen(wib)) {
      FlutterForegroundTask.updateService(
        notificationText: 'Bursa tutup. Menunggu jam bursa.',
      );
      return;
    }
    _scanning = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();

      final watch = <String, dynamic>{};
      final rawWatch = prefs.getString('saved_watchlist_prices_v1');
      if (rawWatch != null && rawWatch.isNotEmpty) {
        watch.addAll(jsonDecode(rawWatch) as Map<String, dynamic>);
      }
      var universe = prefs.getStringList(_universeKey) ?? [];
      if (universe.isEmpty) universe = _defaultUniverse;
      final tickers = {...watch.keys, ...universe}.toList();

      final state = <String, dynamic>{};
      final rawState = prefs.getString(_stateKey);
      if (rawState != null) {
        state.addAll(jsonDecode(rawState) as Map<String, dynamic>);
      }
      final today = '${wib.year}-${wib.month}-${wib.day}';
      if (state['date'] != today) {
        state
          ..clear()
          ..['date'] = today;
      }
      final sent = Set<String>.from(state['sent'] as List? ?? []);
      final base = Map<String, dynamic>.from(state['base'] as Map? ?? {});

      final alerts = <String>[];
      final aligned = <String>[];
      final newAligned = <String>[];
      var ok = 0;
      for (var i = 0; i < tickers.length; i += 2) {
        final batch = tickers.sublist(i, min(i + 2, tickers.length));
        final outcomes =
            await Future.wait(batch.map(YahooFinanceService.fetchStock));
        for (final outcome in outcomes) {
          final s = outcome.stock;
          if (s == null) continue;
          ok++;
          final price = s.price.toStringAsFixed(0);
          if (await MtfService.isAligned(s.ticker) == true) {
            aligned.add(s.ticker);
            if (sent.add('${s.ticker}:mtf')) {
              newAligned.add('${s.ticker} Rp $price');
            }
          }
          if (s.isLayakBeli && sent.add('${s.ticker}:layak')) {
            alerts.add('${s.ticker} LAYAK BELI Rp $price (skor ${s.buyScore})');
          }
          if (s.signal == 'BREAKOUT' && sent.add('${s.ticker}:breakout')) {
            alerts.add('${s.ticker} BREAKOUT Rp $price');
          }
          if (watch.containsKey(s.ticker)) {
            final ref = (base[s.ticker] as num?)?.toDouble() ?? s.prevClose;
            final pct = ref > 0 ? (s.price - ref) / ref * 100 : 0.0;
            if (pct >= 1 || pct <= -2) {
              alerts.add(
                  '${s.ticker} ${pct > 0 ? 'naik' : 'turun'} ${pct.abs().toStringAsFixed(1)}% ke Rp $price');
              base[s.ticker] = s.price;
            }
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }

      if (alerts.isNotEmpty) {
        final body = alerts.join('\n');
        await _notifications.show(
          DateTime.now().millisecondsSinceEpoch ~/ 1000,
          '${alerts.length} sinyal saham',
          body,
          NotificationDetails(
            android: AndroidNotificationDetails(
              'stock_alerts',
              'Sinyal saham',
              importance: Importance.max,
              priority: Priority.high,
              styleInformation: BigTextStyleInformation(body),
            ),
          ),
        );
      }

      if (newAligned.isNotEmpty) {
        final body =
            'Searah naik 5m, 15m, 30m, 1J, 4J, Harian:\n${newAligned.join('\n')}';
        await _notifications.show(
          1001,
          'BUY searah: ${newAligned.length} saham',
          body,
          NotificationDetails(
            android: AndroidNotificationDetails(
              'mtf_alerts',
              'Sinyal BUY searah',
              importance: Importance.max,
              priority: Priority.high,
              styleInformation: BigTextStyleInformation(body),
            ),
          ),
        );
      }
      FlutterForegroundTask.sendDataToMain(aligned);

      state['sent'] = sent.toList();
      state['base'] = base;
      await prefs.setString(_stateKey, jsonEncode(state));

      FlutterForegroundTask.updateService(
        notificationText: ok == 0
            ? 'Scan ${_clock(wib)} WIB gagal. Cek koneksi internet.'
            : 'Scan terakhir ${_clock(wib)} WIB: $ok/${tickers.length} saham',
      );
    } catch (e) {
      FlutterForegroundTask.updateService(notificationText: 'Scan gagal: $e');
    } finally {
      _scanning = false;
    }
  }
}

// ================== SEARAH MULTI TIMEFRAME ==================

class MtfService {
  /// true = naik di semua timeframe, false = tidak, null = data gagal diambil.
  static Future<bool?> isAligned(String ticker) async {
    // Harian dicek dulu; berhenti di timeframe pertama yang tidak naik.
    final daily = await _bars(ticker, '1d', '6mo');
    if (daily == null) return null;
    if (!_isUp(daily.map((b) => b.value).toList())) return false;

    final hourly = await _bars(ticker, '60m', '3mo');
    if (hourly == null) return null;
    if (!_isUp(hourly.map((b) => b.value).toList())) return false;
    if (!_isUp(_toFourHour(hourly))) return false;

    for (final tf in const [('30m', '1mo'), ('15m', '1mo'), ('5m', '5d')]) {
      final bars = await _bars(ticker, tf.$1, tf.$2);
      if (bars == null) return null;
      if (!_isUp(bars.map((b) => b.value).toList())) return false;
    }
    return true;
  }

  /// Naik: harga di atas EMA20 dan EMA9 di atas EMA20.
  static bool _isUp(List<double> closes) {
    if (closes.length < 21) return false;
    double ema(int period) {
      final k = 2 / (period + 1);
      var value = closes.first;
      for (final c in closes.skip(1)) {
        value = c * k + value * (1 - k);
      }
      return value;
    }

    final slow = ema(20);
    return closes.last > slow && ema(9) > slow;
  }

  // Candle 4 jam disusun dari candle 1 jam: sebelum 13.00 WIB dan sesudahnya.
  static List<double> _toFourHour(List<MapEntry<DateTime, double>> hourly) {
    final blocks = <String, double>{};
    for (final b in hourly) {
      final t = b.key;
      blocks['${t.year}-${t.month}-${t.day}-${t.hour < 13 ? 1 : 2}'] = b.value;
    }
    return blocks.values.toList();
  }

  /// Daftar (waktu WIB, harga penutupan).
  static Future<List<MapEntry<DateTime, double>>?> _bars(
      String ticker, String interval, String range) async {
    for (final host in ['query1.finance.yahoo.com', 'query2.finance.yahoo.com']) {
      try {
        final response = await http.get(
          Uri.parse(
              'https://$host/v8/finance/chart/$ticker.JK?range=$range&interval=$interval'),
          headers: YahooFinanceService._headers,
        ).timeout(const Duration(seconds: 12));
        if (response.statusCode != 200) continue;
        final item = jsonDecode(response.body)['chart']['result'][0];
        final times = item['timestamp'] as List<dynamic>;
        final closes = item['indicators']['quote'][0]['close'] as List<dynamic>;
        final bars = <MapEntry<DateTime, double>>[];
        for (var i = 0; i < min(times.length, closes.length); i++) {
          final c = closes[i];
          if (c is! num) continue;
          final wib = DateTime.fromMillisecondsSinceEpoch(
            (times[i] as int) * 1000,
            isUtc: true,
          ).add(const Duration(hours: 7));
          bars.add(MapEntry(wib, c.toDouble()));
        }
        return bars;
      } catch (_) {}
    }
    return null;
  }
}
