import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

final FlutterLocalNotificationsPlugin _notifPlugin =
    FlutterLocalNotificationsPlugin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationHelper.init();
  runApp(const IdxScannerApp());
}

class NotificationHelper {
  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await _notifPlugin.initialize(initSettings);

    final androidPlugin = _notifPlugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.requestNotificationsPermission();
    _initialized = true;
  }

  static Future<void> showStockAlert({
    required int id,
    required String title,
    required String body,
  }) async {
    await init();
    const androidDetails = AndroidNotificationDetails(
      'idx_watchlist_alerts',
      'IDX Watchlist Alerts',
      channelDescription:
          'Notifikasi kenaikan harga saham Watchlist lengkap dengan Entry, TP, dan SL',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      styleInformation: BigTextStyleInformation(''),
    );
    const details = NotificationDetails(android: androidDetails);
    await _notifPlugin.show(id, title, body, details);
  }
}

enum ScanTimeframe {
  m5('5m', '5m', '5d', '5m', false),
  m15('15m', '15m', '1mo', '15m', false),
  m30('30m', '30m', '1mo', '30m', false),
  m60('60m', '60m', '1mo', '60m', false),
  h4('4j', '4 Jam', '3mo', '60m', true),
  d1('1d', 'Daily', '3mo', '1d', false);

  final String shortLabel;
  final String displayLabel;
  final String range;
  final String yahooInterval;
  final bool aggregate4h;

  const ScanTimeframe(
    this.shortLabel,
    this.displayLabel,
    this.range,
    this.yahooInterval,
    this.aggregate4h,
  );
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
  final String tfLabel;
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
    required this.tfLabel,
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

  static Future<FetchOutcome> fetchStock(
    String rawTicker, {
    required ScanTimeframe timeframe,
  }) async {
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
        'https://$host/v8/finance/chart/$clean.JK?range=${timeframe.range}&interval=${timeframe.yahooInterval}',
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

        final rawCandles = <CandleData>[];
        for (int i = 0; i < len; i++) {
          final o = opensRaw[i];
          final h = highsRaw[i];
          final l = lowsRaw[i];
          final c = closesRaw[i];
          final v = volsRaw[i];
          if (o is num && h is num && l is num && c is num) {
            rawCandles.add(CandleData(
              open: o.toDouble(),
              high: h.toDouble(),
              low: l.toDouble(),
              close: c.toDouble(),
              volume: v is num ? v.toDouble() : 0.0,
            ));
          }
        }

        final baseCandles =
            timeframe.aggregate4h ? _aggregateCandles(rawCandles, 4) : rawCandles;

        if (baseCandles.length < 2) {
          lastError = 'Histori kurang (<2 candle)';
          continue;
        }

        // Hitung SMA20 untuk setiap candle
        final closes = <double>[];
        final volumes = <double>[];
        final highs = <double>[];
        final lows = <double>[];
        final allCandles = <CandleData>[];

        for (final c in baseCandles) {
          closes.add(c.close);
          volumes.add(c.volume);
          highs.add(c.high);
          lows.add(c.low);
          double? smaPoint;
          if (closes.length >= 20) {
            final slice = closes.sublist(closes.length - 20);
            smaPoint = slice.reduce((a, b) => a + b) / 20.0;
          }
          allCandles.add(CandleData(
            open: c.open,
            high: c.high,
            low: c.low,
            close: c.close,
            volume: c.volume,
            sma20: smaPoint,
          ));
        }

        final displayCandles = allCandles.length > 32
            ? allCandles.sublist(allCandles.length - 32)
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

        final latestVol = volumes.isNotEmpty ? volumes.last : 0.0;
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
          tfLabel: timeframe.displayLabel,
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
          tfLabel: timeframe.displayLabel,
        );

        return FetchOutcome(
          stock: StockScanResult(
            ticker: clean,
            companyName: companyName,
            tfLabel: timeframe.displayLabel,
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

  static List<CandleData> _aggregateCandles(List<CandleData> input, int groupSize) {
    final result = <CandleData>[];
    for (int i = 0; i < input.length; i += groupSize) {
      final chunk = input.sublist(i, min(i + groupSize, input.length));
      if (chunk.isEmpty) continue;
      final open = chunk.first.open;
      final close = chunk.last.close;
      final high = chunk.map((c) => c.high).reduce(max);
      final low = chunk.map((c) => c.low).reduce(min);
      final vol = chunk.map((c) => c.volume).reduce((a, b) => a + b);
      result.add(CandleData(
        open: open,
        high: high,
        low: low,
        close: close,
        volume: vol,
      ));
    }
    return result;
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
    required String tfLabel,
  }) {
    final entryLow = max(1.0, (price * 0.985).roundToDouble());
    final entryHigh = max(entryLow, (price * 1.005).roundToDouble());
    final midEntry = (entryLow + entryHigh) / 2.0;

    double rawSl = min(low5d * 0.99, midEntry * 0.96);
    final minAllowedSl = midEntry * 0.935;
    final maxAllowedSl = midEntry * 0.97;
    double sl = rawSl.clamp(minAllowedSl, maxAllowedSl).roundToDouble();
    if (sl >= midEntry) sl = (midEntry * 0.96).roundToDouble();

    final riskPerShare = max(1.0, midEntry - sl);
    final riskPct = (riskPerShare / midEntry) * 100.0;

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
          'Pada TF $tfLabel, RSI ${rsi14.toStringAsFixed(1)} sudah jenuh beli. Lebih bijak tunggu koreksi dekat SMA20 (Rp ${sma20.toStringAsFixed(0)}).';
    } else if (isLayakBeli && volumeRatio >= 1.5 && price >= sma20) {
      aiAction = 'BUY ON BREAKOUT';
      aiSummary =
          'TF $tfLabel kuat: harga di atas SMA20 dengan lonjakan volume ${volumeRatio.toStringAsFixed(2)}x. Area Entry Rp ${entryLow.toStringAsFixed(0)}–${entryHigh.toStringAsFixed(0)}, SL Rp ${sl.toStringAsFixed(0)}, TP1 Rp ${tp1.toStringAsFixed(0)} (R:R 1:${rrRatio.toStringAsFixed(1)}).';
    } else if (isLayakBeli && rsi14 <= 40) {
      aiAction = 'BUY ON WEAKNESS';
      aiSummary =
          'TF $tfLabel RSI rendah (${rsi14.toStringAsFixed(1)}), peluang pantulan teknikal. Cicil porsi kecil dan disiplin SL di Rp ${sl.toStringAsFixed(0)}.';
    } else if (isLayakBeli) {
      aiAction = 'AKUMULASI BERTAHAP';
      aiSummary =
          'Struktur TF $tfLabel sehat (skor $buyScore/100). Pantau entry di Rp ${entryLow.toStringAsFixed(0)}–${entryHigh.toStringAsFixed(0)} dengan konfirmasi volume >1.2x.';
    } else if (buyScore >= 45 && changePct >= 0) {
      aiAction = 'PANTAU / WAIT & SEE';
      aiSummary =
          'Pada TF $tfLabel mulai ada sinyal positif tapi belum lengkap. Tunggu penutupan kuat di atas SMA20 (Rp ${sma20.toStringAsFixed(0)}).';
    } else {
      aiAction = 'TUNGGU KONFIRMASI';
      aiSummary =
          'Pada TF $tfLabel tekanan jual masih dominan atau volume tipis. Belum ideal untuk entry baru.';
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
    required String tfLabel,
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
        'TF $tfLabel: harga di atas SMA20 (${sma20.toStringAsFixed(0)}, +${distSma.toStringAsFixed(1)}%).',
      );
    } else if (distSma > 12.0) {
      score += 12;
      risks.add(
        'Harga sudah jauh di atas SMA20 (+${distSma.toStringAsFixed(1)}%), rawan pullback.',
      );
    } else if (distSma >= -3.5) {
      score += 14;
      reasons.add(
        'Harga menempel di bawah SMA20 (${sma20.toStringAsFixed(0)}) — dekat titik breakout.',
      );
    } else {
      risks.add(
        'Harga masih di bawah SMA20 (${distSma.toStringAsFixed(1)}%), tren masih tertekan.',
      );
    }

    if (volumeRatio >= 1.5) {
      score += 25;
      reasons.add(
        'Volume melonjak ${volumeRatio.toStringAsFixed(2)}x dari rata-rata 10 candle.',
      );
    } else if (volumeRatio >= 1.15) {
      score += 15;
      reasons.add(
        'Volume mulai ramai (${volumeRatio.toStringAsFixed(2)}x rata-rata).',
      );
    } else if (volumeRatio < 0.7) {
      score -= 5;
      risks.add(
        'Volume relatif sepi (${volumeRatio.toStringAsFixed(2)}x).',
      );
    }

    if (rsi14 >= 40 && rsi14 <= 65) {
      score += 20;
      reasons.add(
        'RSI ${rsi14.toStringAsFixed(1)} di zona sehat (belum jenuh beli).',
      );
    } else if (rsi14 >= 25 && rsi14 < 40) {
      score += 15;
      reasons.add(
        'RSI ${rsi14.toStringAsFixed(1)} rendah — potensi rebound.',
      );
    } else if (rsi14 > 65 && rsi14 <= 72) {
      score += 8;
      risks.add('RSI ${rsi14.toStringAsFixed(1)} mendekati area jenuh beli.');
    } else if (rsi14 > 72) {
      score -= 15;
      risks.add(
        'RSI ${rsi14.toStringAsFixed(1)} sudah OVERBOUGHT.',
      );
    }

    if (changePct >= 0.4 && changePct <= 8.0) {
      score += 15;
      reasons.add(
        'Perubahan candle TF $tfLabel positif (+${changePct.toStringAsFixed(2)}%).',
      );
    } else if (changePct > 8.0) {
      score += 8;
      risks.add(
        'Sudah naik tinggi (+${changePct.toStringAsFixed(2)}%), hati-hati profit taking.',
      );
    } else if (changePct <= -3.0) {
      score -= 10;
      risks.add(
        'Tekanan jual cukup kuat (${changePct.toStringAsFixed(2)}%).',
      );
    }

    final body = (lastCandle.close - lastCandle.open).abs();
    final lowerWick = min(lastCandle.open, lastCandle.close) - lastCandle.low;
    if (lastCandle.isBullish && lastCandle.close > lastCandle.open) {
      score += 10;
      reasons.add('Candle terakhir bullish (close > open).');
    } else if (lowerWick > body * 1.5 && body >= 0) {
      score += 8;
      reasons.add('Muncul ekor bawah panjang (minat beli di bawah).');
    }

    final upsidePct =
        high1m > price && price > 0 ? ((high1m - price) / price) * 100 : 0.0;
    if (upsidePct >= 3.0) {
      score += 5;
      reasons.add(
        'Jarak ke resistance 20 candle (Rp ${high1m.toStringAsFixed(0)}) masih +${upsidePct.toStringAsFixed(1)}%.',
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
    if (volRatio >= 1.5 && changePct >= 0.8) return 'BREAKOUT';
    if (rsi14 <= 32.0) return 'OVERSOLD';
    if (rsi14 >= 72.0) return 'OVERBOUGHT';
    if (changePct >= 1.2 && price >= sma20) return 'MOMENTUM';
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
    'WATCHLIST',
    'BREAKOUT',
    'OVERSOLD',
    'MOMENTUM',
    'OVERBOUGHT'
  ];

  ScanTimeframe _selectedTimeframe = ScanTimeframe.d1;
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
  }

  Future<void> _initAndScan() async {
    await _loadSavedWatchlist();
    if (!mounted) return;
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

  Future<void> _sendSystemNotification(StockScanResult s, String header) async {
    final p = s.plan;
    final body =
        'TF ${s.tfLabel} · Harga Rp ${s.price.toStringAsFixed(0)} (${s.changePct >= 0 ? '+' : ''}${s.changePct.toStringAsFixed(2)}%)\n'
        'ENTRY: ${p.entryLow.toStringAsFixed(0)}–${p.entryHigh.toStringAsFixed(0)}\n'
        'TP1: ${p.tp1.toStringAsFixed(0)} (+${p.reward1Pct.toStringAsFixed(1)}%) | TP2: ${p.tp2.toStringAsFixed(0)}\n'
        'SL: ${p.sl.toStringAsFixed(0)} (-${p.riskPct.toStringAsFixed(1)}%) | R:R 1:${p.rrRatio.toStringAsFixed(1)}';
    await NotificationHelper.showStockAlert(
      id: s.ticker.hashCode & 0x7fffffff,
      title: header,
      body: body,
    );
  }

  Future<void> _testNotification() async {
    if (_results.isNotEmpty) {
      final top = _results.first;
      await _sendSystemNotification(
        top,
        '🚀 Contoh Notif: ${top.ticker} (${top.plan.aiAction})',
      );
    } else {
      await NotificationHelper.showStockAlert(
        id: 1,
        title: '🚀 Tes Notifikasi IDX Scanner',
        body: 'ENTRY: 9.700–9.900 | TP1: 10.250 | SL: 9.450 | R:R 1:1.7',
      );
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Notifikasi tes dikirim! Cek bagian atas layar HP Anda.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  void dispose() {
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
    if (saved) {
      await _sendSystemNotification(
        stock,
        '⭐ ${stock.ticker} Disimpan ke Watchlist',
      );
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? '⭐ ${stock.ticker} disimpan ke Watchlist & notif aktif.'
              : '${stock.ticker} dihapus dari Watchlist.',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _changeTimeframe(ScanTimeframe tf) async {
    if (_selectedTimeframe == tf) return;
    setState(() {
      _selectedTimeframe = tf;
      _results = [];
    });
    final all = {..._savedWatchlist.keys, ..._scanUniverse}.toList();
    await _scanTickers(all, replaceAll: true);
  }

  Future<void> _scanTickers(
    List<String> tickers, {
    bool replaceAll = false,
    bool silentWatchlistCheck = false,
  }) async {
    if (tickers.isEmpty) return;

    final tf = _selectedTimeframe;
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
        batch.map((t) async => MapEntry(
              t,
              await YahooFinanceService.fetchStock(t, timeframe: tf),
            )),
      );

      if (!mounted || currentRun != _scanRunId) return;

      for (final entry in outcomes) {
        final s = entry.value.stock;
        if (s != null) {
          final prevSeen = _lastSeenPrices[s.ticker];
          if (_savedWatchlist.containsKey(s.ticker) &&
              prevSeen != null &&
              s.price > prevSeen) {
            final pct = ((s.price - prevSeen) / prevSeen) * 100;
            risingAlerts.add(
                '${s.ticker} naik ke Rp ${s.price.toStringAsFixed(0)} (+${pct.toStringAsFixed(2)}%)');
            // Kirim notifikasi asli ke layar atas HP lengkap Entry/TP/SL
            _sendSystemNotification(
              s,
              '🚀 ${s.ticker} NAIK +${pct.toStringAsFixed(2)}% (Rp ${s.price.toStringAsFixed(0)})',
            );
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
      return 'Ketuk ⭐ di saham LAYAK BELI untuk menyimpannya ke Watchlist & terima notif Entry/TP/SL di layar atas HP';
    }

    final gainers = watchStocks.where((s) {
      final base = _savedWatchlist[s.ticker] ?? s.prevClose;
      return s.changePct > 0 || s.price > base;
    }).toList();

    final sourceList = gainers.isNotEmpty ? gainers : watchStocks;
    return sourceList.map((s) {
      final p = s.plan;
      final arrow = s.changePct >= 0 ? '▲' : '▼';
      return '$arrow ${s.ticker} Rp ${s.price.toStringAsFixed(0)} (${s.changePct >= 0 ? '+' : ''}${s.changePct.toStringAsFixed(2)}%) · E:${p.entryLow.toStringAsFixed(0)} TP:${p.tp1.toStringAsFixed(0)} SL:${p.sl.toStringAsFixed(0)}';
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
              '${s.companyName} · TF ${s.tfLabel}',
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
                valueColor: p.rrRatio >= 1.5
                    ? const Color(0xFF00C896)
                    : const Color(0xFFF59E0B),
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
                      'Candle ${s.tfLabel} (${s.candles.length} bar) + Volume',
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
              _miniMetric('Avg Vol 10', _formatNumber(s.avgVolume10)),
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
                'Range 20',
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
              'Memindai TF ${_selectedTimeframe.displayLabel}: $_scanDone/$_scanTotal saham...',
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
                    ? 'Belum ada saham yang memenuhi skor LAYAK BELI di TF ${_selectedTimeframe.displayLabel}.'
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
            Text(
              'IDX Scanner v1.6 · ${_selectedTimeframe.displayLabel}',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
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
            icon: const Icon(Icons.notification_add_outlined, size: 21),
            tooltip: 'Tes Notifikasi Layar HP',
            onPressed: _testNotification,
          ),
          IconButton(
            icon: Icon(
              _autoMonitor ? Icons.notifications_active : Icons.notifications_off,
              color: _autoMonitor ? const Color(0xFF00C896) : null,
              size: 21,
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
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddTickerDialog,
        icon: const Icon(Icons.add),
        label: const Text('Ticker'),
      ),
      body: Column(
        children: [
          RunningTickerBar(
            text: _buildRunningTickerText(),
            accentColor: _savedWatchlist.isNotEmpty
                ? const Color(0xFF00C896)
                : const Color(0xFFF59E0B),
            onTap: () => setState(() => _selectedFilter = 'WATCHLIST'),
          ),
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

          // Bar Pilihan Time Frame: 5m, 15m, 30m, 60m, 4 Jam, Daily
          Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: ScanTimeframe.values.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final tf = ScanTimeframe.values[idx];
                final active = _selectedTimeframe == tf;
                return GestureDetector(
                  onTap: () => _changeTimeframe(tf),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active
                          ? const Color(0xFF38BDF8).withValues(alpha: 0.22)
                          : const Color(0xFF161B22),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: active
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF21262D),
                      ),
                    ),
                    child: Text(
                      tf.displayLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: active ? FontWeight.bold : FontWeight.w500,
                        color: active
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF8B949E),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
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
                  onSelected: (_) => setState(() => _selectedFilter = f),
                );
              },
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
                                              'E: ${s.plan.entryLow.toStringAsFixed(0)}–${s.plan.entryHigh.toStringAsFixed(0)} · TP1: ${s.plan.tp1.toStringAsFixed(0)} · SL: ${s.plan.sl.toStringAsFixed(0)}',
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
