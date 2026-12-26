import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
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

class StockScanResult {
  final String ticker;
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
  final String signal;

  const StockScanResult({
    required this.ticker,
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
    required this.signal,
  });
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
        'https://$host/v8/finance/chart/$clean.JK?range=2mo&interval=1d',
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
        final closes = ((quote['close'] as List<dynamic>?) ?? [])
            .whereType<num>()
            .map((e) => e.toDouble())
            .toList();
        final volumes = ((quote['volume'] as List<dynamic>?) ?? [])
            .whereType<num>()
            .map((e) => e.toDouble())
            .toList();
        final highs = ((quote['high'] as List<dynamic>?) ?? [])
            .whereType<num>()
            .map((e) => e.toDouble())
            .toList();
        final lows = ((quote['low'] as List<dynamic>?) ?? [])
            .whereType<num>()
            .map((e) => e.toDouble())
            .toList();

        if (closes.length < 2) {
          lastError = 'Histori kurang (<2 hari)';
          continue;
        }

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

        final signal =
            _classifySignal(changePct, volRatio, rsi14, latestPrice, sma20);

        return FetchOutcome(
          stock: StockScanResult(
            ticker: clean,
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
            signal: signal,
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

class ScannerHomePage extends StatefulWidget {
  const ScannerHomePage({super.key});

  @override
  State<ScannerHomePage> createState() => _ScannerHomePageState();
}

class _ScannerHomePageState extends State<ScannerHomePage> {
  final List<String> _watchlist = [
    'BBCA', 'BBRI', 'BMRI', 'BBNI', 'TLKM',
    'ASII', 'ICBP', 'INDF', 'UNVR', 'ADRO',
    'ANTM', 'BRPT', 'AMRT', 'KLBF', 'PGAS',
    'PTBA', 'CPIN', 'MDKA', 'TPIA', 'GOTO',
  ];

  final List<String> _filters = [
    'SEMUA',
    'BREAKOUT',
    'OVERSOLD',
    'MOMENTUM',
    'OVERBOUGHT'
  ];

  String _selectedFilter = 'SEMUA';
  String _searchQuery = '';
  String _sortBy = 'change';
  bool _isLoading = false;
  bool _hasScannedOnce = false;
  int _scanRunId = 0;
  int _scanDone = 0;
  int _scanTotal = 0;
  String? _lastErrorSummary;
  DateTime? _lastUpdated;
  List<StockScanResult> _results = [];

  @override
  void initState() {
    super.initState();
    _scanTickers(_watchlist, replaceAll: true);
  }

  Future<void> _scanTickers(List<String> tickers, {bool replaceAll = false}) async {
    if (tickers.isEmpty) return;

    final currentRun = ++_scanRunId;
    setState(() {
      _isLoading = true;
      _scanDone = 0;
      _scanTotal = tickers.length;
      if (replaceAll) {
        _lastErrorSummary = null;
      }
    });

    final fetched = <StockScanResult>[];
    final failed = <String, String>{};

    // Batch kecil (2 ticker) + jeda 250ms agar tidak terkena rate limit Yahoo Finance
    for (int i = 0; i < tickers.length; i += 2) {
      if (!mounted || currentRun != _scanRunId) return;

      final batch = tickers.sublist(i, min(i + 2, tickers.length));
      final outcomes = await Future.wait(
        batch.map((t) async => MapEntry(t, await YahooFinanceService.fetchStock(t))),
      );

      if (!mounted || currentRun != _scanRunId) return;

      for (final entry in outcomes) {
        if (entry.value.stock != null) {
          fetched.add(entry.value.stock!);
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
    if (failed.isNotEmpty) {
      final sampleReason = failed.values.first;
      final sampleTickers = failed.keys.take(4).join(', ');
      final extra = failed.length > 4 ? ' (+${failed.length - 4})' : '';
      errorSummary = 'Gagal: $sampleTickers$extra — $sampleReason';
    }

    setState(() {
      _hasScannedOnce = true;
      _lastUpdated = DateTime.now();
      _lastErrorSummary = errorSummary;
      _isLoading = false;
    });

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
    bool replaceWatchlist = false;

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
                value: replaceWatchlist,
                onChanged: (v) => setDialogState(() => replaceWatchlist = v ?? false),
                title: const Text(
                  'Ganti seluruh watchlist dengan input ini',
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
                      content: Text('Masukkan kode saham valid (contoh: BRIS, ITMG).'),
                    ),
                  );
                  return;
                }
                setState(() {
                  if (replaceWatchlist) {
                    _watchlist
                      ..clear()
                      ..addAll(codes);
                    _results = [];
                  } else {
                    for (final code in codes.reversed) {
                      if (!_watchlist.contains(code)) {
                        _watchlist.insert(0, code);
                      }
                    }
                  }
                  _selectedFilter = 'SEMUA';
                  _searchQuery = '';
                });
                _scanTickers(codes, replaceAll: replaceWatchlist);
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
      final matchesFilter =
          _selectedFilter == 'SEMUA' || s.signal == _selectedFilter;
      final matchesSearch =
          _searchQuery.isEmpty || s.ticker.contains(_searchQuery.toUpperCase());
      return matchesFilter && matchesSearch;
    }).toList();

    list.sort((a, b) {
      switch (_sortBy) {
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

  String _formatNumber(double val) {
    if (val >= 1e9) return '${(val / 1e9).toStringAsFixed(2)}B';
    if (val >= 1e6) return '${(val / 1e6).toStringAsFixed(2)}M';
    if (val >= 1e3) return '${(val / 1e3).toStringAsFixed(1)}K';
    return val.toStringAsFixed(0);
  }

  void _openDetail(StockScanResult stock) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF161B22),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${stock.ticker}.JK',
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                Chip(
                  label: Text(
                    stock.signal,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  backgroundColor: _signalColor(stock.signal).withValues(alpha: 0.2),
                  side: BorderSide(color: _signalColor(stock.signal)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Rp ${stock.price.toStringAsFixed(0)}  (${stock.changePct >= 0 ? '+' : ''}${stock.changePct.toStringAsFixed(2)}%)',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: stock.changePct >= 0
                    ? const Color(0xFF00C896)
                    : const Color(0xFFFF5C5C),
              ),
            ),
            const SizedBox(height: 16),
            _detailRow('Prev Close', 'Rp ${stock.prevClose.toStringAsFixed(0)}'),
            _detailRow('Volume', _formatNumber(stock.volume)),
            _detailRow(
                'Volume Ratio (vs 10D)', '${stock.volumeRatio.toStringAsFixed(2)}x'),
            _detailRow('RSI (14)', stock.rsi14.toStringAsFixed(1)),
            _detailRow('SMA (20)', 'Rp ${stock.sma20.toStringAsFixed(0)}'),
            _detailRow('Range 20 Hari',
                'Rp ${stock.low1m.toStringAsFixed(0)} - Rp ${stock.high1m.toStringAsFixed(0)}'),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Color(0xFF8B949E))),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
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
              onPressed: () => _scanTickers(_watchlist, replaceAll: true),
              icon: const Icon(Icons.refresh),
              label: const Text('Coba Scan Lagi'),
            ),
          ),
        ],
      );
    }

    return ListView(
      children: const [
        SizedBox(height: 100),
        Center(
          child: Text(
            'Tidak ada saham yang cocok dengan filter ini.',
            style: TextStyle(color: Color(0xFF8B949E)),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredResults;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D1117),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('IDX Scanner v1.2',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(
              _isLoading
                  ? 'Memindai $_scanDone/$_scanTotal emiten...'
                  : _lastUpdated != null
                      ? 'Update: ${_lastUpdated!.hour.toString().padLeft(2, '0')}:${_lastUpdated!.minute.toString().padLeft(2, '0')} · ${_results.length}/${_watchlist.length} emiten'
                      : 'Siap memindai Yahoo Finance',
              style: const TextStyle(fontSize: 11, color: Color(0xFF8B949E)),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.sort),
            tooltip: 'Urutkan',
            onSelected: (val) => setState(() => _sortBy = val),
            itemBuilder: (_) => const [
              PopupMenuItem(
                  value: 'change', child: Text('Urutkan: % Change Tertinggi')),
              PopupMenuItem(
                  value: 'volume', child: Text('Urutkan: Volume Spike')),
              PopupMenuItem(value: 'rsi', child: Text('Urutkan: RSI Terendah')),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => _scanTickers(_watchlist, replaceAll: true),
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
                return ChoiceChip(
                  label: Text(f, style: const TextStyle(fontSize: 12)),
                  selected: selected,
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
              onRefresh: () => _scanTickers(_watchlist, replaceAll: true),
              child: items.isEmpty
                  ? _buildEmptyState()
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                      itemCount: items.length,
                      itemBuilder: (_, idx) {
                        final s = items[idx];
                        final isUp = s.changePct >= 0;
                        final sigColor = _signalColor(s.signal);
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _openDetail(s),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              s.ticker,
                                              style: const TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: sigColor.withValues(
                                                    alpha: 0.16),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                border: Border.all(
                                                    color: sigColor.withValues(
                                                        alpha: 0.7)),
                                              ),
                                              child: Text(
                                                s.signal,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color: sigColor,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Vol: ${s.volumeRatio.toStringAsFixed(2)}x  ·  RSI: ${s.rsi14.toStringAsFixed(1)}  ·  SMA20: ${s.sma20.toStringAsFixed(0)}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF8B949E),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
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
