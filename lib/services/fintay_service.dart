import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

String _classificarAcao(String ticker, String classe) {
  final codigo = ticker.toUpperCase().trim();
  final base = classe.trim().toLowerCase();
  if (base == 'unit') return 'Unit';
  if (base == 'fii' || base.contains('imobili')) return 'FII';
  if (base == 'ação' || base == 'stock') {
    if (RegExp(r'3
  final valor = classe.trim().toLowerCase();
  final categoria = grupo.trim().toLowerCase();

  if (valor == 'fii' ||
      valor.contains('imobili') ||
      categoria.contains('fii') ||
      categoria.contains('real_estate')) {
    return 'FII';
  }
  if (valor == 'acao' || valor == 'stock' || categoria == 'stock') {
    return 'Ação';
  }
  if (valor == 'unit') return 'Unit';
  if (valor == 'etf') return 'ETF';
  if (valor == 'bdr') return 'BDR';
  return classe.isEmpty ? 'Outro' : classe;
}

class AtivoCatalogo {
  const AtivoCatalogo({
    required this.ticker,
    required this.nome,
    required this.classe,
    this.precoFechamento,
  });

  final String ticker;
  final String nome;
  final String classe;
  final double? precoFechamento;

  factory AtivoCatalogo.fromJson(Map<String, dynamic> json) {
    final ticker = (json['ticker'] ?? '').toString().toUpperCase();
    final classeBase = _normalizarClasse(
      (json['asset_class'] ?? '').toString(),
      (json['asset_group'] ?? '').toString(),
    );
    return AtivoCatalogo(
      ticker: ticker,
      nome: (json['name'] ?? '').toString(),
      classe: _classificarAcao(ticker, classeBase),
      precoFechamento: (json['latest_close'] as num?)?.toDouble(),
    );
  }
}

class Cotacao {
  const Cotacao({
    required this.ticker,
    required this.nome,
    required this.preco,
    required this.variacaoPercentual,
    required this.horario,
    required this.estadoMercado,
    required this.dataPregao,
  });

  final String ticker;
  final String nome;
  final String horario;
  final String estadoMercado;
  final String dataPregao;
  final double preco;
  final double variacaoPercentual;

  factory Cotacao.fromJson(Map<String, dynamic> json) {
    return Cotacao(
      ticker: (json['ticker'] ?? '').toString().toUpperCase(),
      nome: (json['name'] ?? '').toString(),
      preco: (json['price'] as num?)?.toDouble() ?? 0,
      variacaoPercentual: (json['change_pct'] as num?)?.toDouble() ?? 0,
      horario: (json['as_of'] ?? '').toString(),
      estadoMercado: (json['market_state'] ?? '').toString().toLowerCase(),
      dataPregao: (json['session_date'] ?? '').toString(),
    );
  }
}


class ProventoFuturo {
  const ProventoFuturo({
    required this.ticker,
    required this.tipo,
    required this.dataPagamento,
    required this.valorPorAtivo,
    this.dataEx,
  });

  final String ticker;
  final String tipo;
  final DateTime dataPagamento;
  final double valorPorAtivo;
  final DateTime? dataEx;

  factory ProventoFuturo.fromJson(Map<String, dynamic> json) {
    return ProventoFuturo(
      ticker: (json['ticker'] ?? '').toString().toUpperCase(),
      tipo: (json['event_type'] ?? '').toString().toLowerCase(),
      dataPagamento: DateTime.parse((json['payment_date'] ?? '').toString()),
      valorPorAtivo: (json['value_per_share'] as num?)?.toDouble() ?? 0,
      dataEx: DateTime.tryParse((json['ex_date'] ?? '').toString()),
    );
  }

  String get descricao {
    switch (tipo) {
      case 'jcp':
        return 'Juros sobre capital próprio';
      case 'rendimento':
        return 'Rendimento';
      case 'dividendo':
        return 'Dividendo';
      default:
        return tipo.toUpperCase();
    }
  }
}

class FintayService {
  FintayService({http.Client? client})
      : _client = client ?? http.Client();

  static const String _baseUrl = 'https://api.fintay.com.br/v1';
  static const String _keyName = 'fintay_api_key';
  static const String _buildTimeApiKey = String.fromEnvironment('FINTAY_API_KEY');
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  final http.Client _client;

  Future<void> salvarChave(String chave) async {
    final valor = chave.trim();
    if (valor.isEmpty) {
      throw Exception('A chave da API não pode ficar vazia.');
    }
    await _storage.write(key: _keyName, value: valor);
  }

  Future<bool> possuiChave() async {
    final chave = await _storage.read(key: _keyName);
    return chave != null && chave.trim().isNotEmpty;
  }

  Future<void> removerChave() async {
    await _storage.delete(key: _keyName);
  }

  Future<Map<String, String>> _headers() async {
    final chaveSalva = await _storage.read(key: _keyName);
    final chave = _buildTimeApiKey.trim().isNotEmpty
        ? _buildTimeApiKey.trim()
        : (chaveSalva ?? '').trim();
    if (chave.isEmpty) {
      throw Exception('A chave da Fintay não foi configurada nesta versão do aplicativo.');
    }
    return {
      'X-API-Key': chave,
      'Accept': 'application/json',
    };
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$_baseUrl$path');
    return uri.replace(queryParameters: query);
  }

  Map<String, dynamic> _parse(http.Response response) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw Exception('Chave da Fintay inválida ou sem permissão.');
    }
    if (response.statusCode == 429) {
      throw Exception('Limite de consultas da Fintay atingido. Tente mais tarde.');
    }
    if (response.statusCode != 200) {
      throw Exception('Erro na Fintay. Código: ${response.statusCode}.');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['success'] != true) {
      throw Exception('A Fintay não confirmou a consulta.');
    }
    return decoded;
  }

  Future<List<AtivoCatalogo>> buscarAtivos(
    String termo, {
    String? classe,
    int pagina = 1,
  }) async {
    final headers = await _headers();
    final classes = classe == null || classe.isEmpty
        ? <String>['acao', 'unit', 'fii']
        : <String>[classe];

    final batches = await Future.wait(classes.map((type) async {
      final query = <String, String>{
        'search': termo.trim(),
        'asset_class': type,
        'page': '$pagina',
        'per_page': '100',
      };
      final response = await _client
          .get(_uri('/b3/tickers', query), headers: headers)
          .timeout(const Duration(seconds: 25));
      final data = _parse(response)['data'];
      if (data is! Map<String, dynamic>) return <AtivoCatalogo>[];
      final items = data['items'];
      if (items is! List) return <AtivoCatalogo>[];
      return items
          .whereType<Map<String, dynamic>>()
          .map(AtivoCatalogo.fromJson)
          .toList();
    }));

    final unique = <String, AtivoCatalogo>{};
    for (final list in batches) {
      for (final asset in list) {
        unique[asset.ticker] = asset;
      }
    }
    return unique.values.toList()
      ..sort((a, b) => a.ticker.compareTo(b.ticker));
  }

  Future<Set<String>> buscarTickersFii() async {
    final headers = await _headers();
    final response = await _client
        .get(
          _uri('/b3/tickers', {
            'asset_class': 'fii',
            'page': '1',
            'per_page': '500',
          }),
          headers: headers,
        )
        .timeout(const Duration(seconds: 25));

    final data = _parse(response)['data'];
    if (data is! Map<String, dynamic>) return <String>{};
    final items = data['items'];
    if (items is! List) return <String>{};

    return items
        .whereType<Map<String, dynamic>>()
        .map((item) => (item['ticker'] ?? '').toString().toUpperCase())
        .where((ticker) => ticker.isNotEmpty)
        .toSet();
  }

  Future<Map<String, Cotacao>> buscarCotacoes(List<String> tickers) async {
    final headers = await _headers();
    final symbols = tickers
        .map((ticker) => ticker.trim().toUpperCase())
        .where((ticker) => ticker.isNotEmpty)
        .toSet()
        .toList();

    final output = <String, Cotacao>{};
    for (var i = 0; i < symbols.length; i += 20) {
      final group = symbols.skip(i).take(20).join(',');
      final response = await _client
          .get(_uri('/live/quotes', {'tickers': group}), headers: headers)
          .timeout(const Duration(seconds: 25));
      final data = _parse(response)['data'];
      if (data is! List) continue;

      for (final item in data.whereType<Map<String, dynamic>>()) {
        final quote = Cotacao.fromJson(item);
        output[quote.ticker] = quote;
      }
    }
    return output;
  }


  Future<List<ProventoFuturo>> buscarProventosFuturos(
    Map<String, int> quantidades,
  ) async {
    if (quantidades.isEmpty) return <ProventoFuturo>[];

    final headers = await _headers();
    final hoje = DateTime.now();
    final inicioProximoMes = DateTime(hoje.year, hoje.month + 1, 1);
    final fimJanela = DateTime(hoje.year + 2, hoje.month, hoje.day);
    String data(DateTime valor) =>
        '${valor.year.toString().padLeft(4, '0')}-${valor.month.toString().padLeft(2, '0')}-${valor.day.toString().padLeft(2, '0')}';

    final response = await _client.get(
      _uri('/b3/events/calendar', {
        'date_from': data(inicioProximoMes),
        'date_to': data(fimJanela),
        'limit': '2000',
      }),
      headers: headers,
    ).timeout(const Duration(seconds: 30));

    final decoded = _parse(response);
    final dados = decoded['data'];
    if (dados is! Map<String, dynamic>) return <ProventoFuturo>[];
    final items = dados['items'];
    if (items is! List) return <ProventoFuturo>[];

    final tickers = quantidades.keys.map((e) => e.toUpperCase()).toSet();
    final permitidos = <String>{'dividendo', 'jcp', 'rendimento'};
    // Remove somente eventos exatamente repetidos pela API.
    final resultado = <ProventoFuturo>[];
    final chavesEventos = <String>{};

    for (final item in items.whereType<Map<String, dynamic>>()) {
      final ticker = (item['ticker'] ?? '').toString().toUpperCase();
      final tipo = (item['event_type'] ?? '').toString().toLowerCase();
      final pagamento = DateTime.tryParse((item['payment_date'] ?? '').toString());
      final valor = (item['value_per_share'] as num?)?.toDouble();

      if (!tickers.contains(ticker) ||
          !permitidos.contains(tipo) ||
          pagamento == null ||
          valor == null ||
          valor <= 0 ||
          pagamento.isBefore(inicioProximoMes)) {
        continue;
      }

      try {
        final evento = ProventoFuturo.fromJson(item);
        final dataEx = evento.dataEx == null ? '' : evento.dataEx!.toIso8601String().substring(0, 10);
        final chaveEvento = [evento.ticker, evento.tipo, pagamento.toIso8601String().substring(0, 10), dataEx, evento.valorPorAtivo.toStringAsFixed(8)].join('|');
        if (chavesEventos.add(chaveEvento)) resultado.add(evento);
      } catch (_) {
        // Ignora apenas registros com dados incompletos.
      }
    }

    resultado.sort((a, b) => a.dataPagamento.compareTo(b.dataPagamento));
    return resultado;
  }

  void dispose() => _client.close();
}
).hasMatch(codigo)) return 'Ação ON';
    if (RegExp(r'4
  final valor = classe.trim().toLowerCase();
  final categoria = grupo.trim().toLowerCase();

  if (valor == 'fii' ||
      valor.contains('imobili') ||
      categoria.contains('fii') ||
      categoria.contains('real_estate')) {
    return 'FII';
  }
  if (valor == 'acao' || valor == 'stock' || categoria == 'stock') {
    return 'Ação';
  }
  if (valor == 'unit') return 'Unit';
  if (valor == 'etf') return 'ETF';
  if (valor == 'bdr') return 'BDR';
  return classe.isEmpty ? 'Outro' : classe;
}

class AtivoCatalogo {
  const AtivoCatalogo({
    required this.ticker,
    required this.nome,
    required this.classe,
    this.precoFechamento,
  });

  final String ticker;
  final String nome;
  final String classe;
  final double? precoFechamento;

  factory AtivoCatalogo.fromJson(Map<String, dynamic> json) {
    final ticker = (json['ticker'] ?? '').toString().toUpperCase();
    final classeBase = _normalizarClasse(
      (json['asset_class'] ?? '').toString(),
      (json['asset_group'] ?? '').toString(),
    );
    return AtivoCatalogo(
      ticker: ticker,
      nome: (json['name'] ?? '').toString(),
      classe: _classificarAcao(ticker, classeBase),
      precoFechamento: (json['latest_close'] as num?)?.toDouble(),
    );
  }
}

class Cotacao {
  const Cotacao({
    required this.ticker,
    required this.nome,
    required this.preco,
    required this.variacaoPercentual,
    required this.horario,
    required this.estadoMercado,
    required this.dataPregao,
  });

  final String ticker;
  final String nome;
  final String horario;
  final String estadoMercado;
  final String dataPregao;
  final double preco;
  final double variacaoPercentual;

  factory Cotacao.fromJson(Map<String, dynamic> json) {
    return Cotacao(
      ticker: (json['ticker'] ?? '').toString().toUpperCase(),
      nome: (json['name'] ?? '').toString(),
      preco: (json['price'] as num?)?.toDouble() ?? 0,
      variacaoPercentual: (json['change_pct'] as num?)?.toDouble() ?? 0,
      horario: (json['as_of'] ?? '').toString(),
      estadoMercado: (json['market_state'] ?? '').toString().toLowerCase(),
      dataPregao: (json['session_date'] ?? '').toString(),
    );
  }
}


class ProventoFuturo {
  const ProventoFuturo({
    required this.ticker,
    required this.tipo,
    required this.dataPagamento,
    required this.valorPorAtivo,
    this.dataEx,
  });

  final String ticker;
  final String tipo;
  final DateTime dataPagamento;
  final double valorPorAtivo;
  final DateTime? dataEx;

  factory ProventoFuturo.fromJson(Map<String, dynamic> json) {
    return ProventoFuturo(
      ticker: (json['ticker'] ?? '').toString().toUpperCase(),
      tipo: (json['event_type'] ?? '').toString().toLowerCase(),
      dataPagamento: DateTime.parse((json['payment_date'] ?? '').toString()),
      valorPorAtivo: (json['value_per_share'] as num?)?.toDouble() ?? 0,
      dataEx: DateTime.tryParse((json['ex_date'] ?? '').toString()),
    );
  }

  String get descricao {
    switch (tipo) {
      case 'jcp':
        return 'Juros sobre capital próprio';
      case 'rendimento':
        return 'Rendimento';
      case 'dividendo':
        return 'Dividendo';
      default:
        return tipo.toUpperCase();
    }
  }
}

class FintayService {
  FintayService({http.Client? client})
      : _client = client ?? http.Client();

  static const String _baseUrl = 'https://api.fintay.com.br/v1';
  static const String _keyName = 'fintay_api_key';
  static const String _buildTimeApiKey = String.fromEnvironment('FINTAY_API_KEY');
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  final http.Client _client;

  Future<void> salvarChave(String chave) async {
    final valor = chave.trim();
    if (valor.isEmpty) {
      throw Exception('A chave da API não pode ficar vazia.');
    }
    await _storage.write(key: _keyName, value: valor);
  }

  Future<bool> possuiChave() async {
    final chave = await _storage.read(key: _keyName);
    return chave != null && chave.trim().isNotEmpty;
  }

  Future<void> removerChave() async {
    await _storage.delete(key: _keyName);
  }

  Future<Map<String, String>> _headers() async {
    final chaveSalva = await _storage.read(key: _keyName);
    final chave = _buildTimeApiKey.trim().isNotEmpty
        ? _buildTimeApiKey.trim()
        : (chaveSalva ?? '').trim();
    if (chave.isEmpty) {
      throw Exception('A chave da Fintay não foi configurada nesta versão do aplicativo.');
    }
    return {
      'X-API-Key': chave,
      'Accept': 'application/json',
    };
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$_baseUrl$path');
    return uri.replace(queryParameters: query);
  }

  Map<String, dynamic> _parse(http.Response response) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw Exception('Chave da Fintay inválida ou sem permissão.');
    }
    if (response.statusCode == 429) {
      throw Exception('Limite de consultas da Fintay atingido. Tente mais tarde.');
    }
    if (response.statusCode != 200) {
      throw Exception('Erro na Fintay. Código: ${response.statusCode}.');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['success'] != true) {
      throw Exception('A Fintay não confirmou a consulta.');
    }
    return decoded;
  }

  Future<List<AtivoCatalogo>> buscarAtivos(
    String termo, {
    String? classe,
    int pagina = 1,
  }) async {
    final headers = await _headers();
    final classes = classe == null || classe.isEmpty
        ? <String>['acao', 'unit', 'fii']
        : <String>[classe];

    final batches = await Future.wait(classes.map((type) async {
      final query = <String, String>{
        'search': termo.trim(),
        'asset_class': type,
        'page': '$pagina',
        'per_page': '100',
      };
      final response = await _client
          .get(_uri('/b3/tickers', query), headers: headers)
          .timeout(const Duration(seconds: 25));
      final data = _parse(response)['data'];
      if (data is! Map<String, dynamic>) return <AtivoCatalogo>[];
      final items = data['items'];
      if (items is! List) return <AtivoCatalogo>[];
      return items
          .whereType<Map<String, dynamic>>()
          .map(AtivoCatalogo.fromJson)
          .toList();
    }));

    final unique = <String, AtivoCatalogo>{};
    for (final list in batches) {
      for (final asset in list) {
        unique[asset.ticker] = asset;
      }
    }
    return unique.values.toList()
      ..sort((a, b) => a.ticker.compareTo(b.ticker));
  }

  Future<Set<String>> buscarTickersFii() async {
    final headers = await _headers();
    final response = await _client
        .get(
          _uri('/b3/tickers', {
            'asset_class': 'fii',
            'page': '1',
            'per_page': '500',
          }),
          headers: headers,
        )
        .timeout(const Duration(seconds: 25));

    final data = _parse(response)['data'];
    if (data is! Map<String, dynamic>) return <String>{};
    final items = data['items'];
    if (items is! List) return <String>{};

    return items
        .whereType<Map<String, dynamic>>()
        .map((item) => (item['ticker'] ?? '').toString().toUpperCase())
        .where((ticker) => ticker.isNotEmpty)
        .toSet();
  }

  Future<Map<String, Cotacao>> buscarCotacoes(List<String> tickers) async {
    final headers = await _headers();
    final symbols = tickers
        .map((ticker) => ticker.trim().toUpperCase())
        .where((ticker) => ticker.isNotEmpty)
        .toSet()
        .toList();

    final output = <String, Cotacao>{};
    for (var i = 0; i < symbols.length; i += 20) {
      final group = symbols.skip(i).take(20).join(',');
      final response = await _client
          .get(_uri('/live/quotes', {'tickers': group}), headers: headers)
          .timeout(const Duration(seconds: 25));
      final data = _parse(response)['data'];
      if (data is! List) continue;

      for (final item in data.whereType<Map<String, dynamic>>()) {
        final quote = Cotacao.fromJson(item);
        output[quote.ticker] = quote;
      }
    }
    return output;
  }


  Future<List<ProventoFuturo>> buscarProventosFuturos(
    Map<String, int> quantidades,
  ) async {
    if (quantidades.isEmpty) return <ProventoFuturo>[];

    final headers = await _headers();
    final hoje = DateTime.now();
    final inicioProximoMes = DateTime(hoje.year, hoje.month + 1, 1);
    final fimJanela = DateTime(hoje.year + 2, hoje.month, hoje.day);
    String data(DateTime valor) =>
        '${valor.year.toString().padLeft(4, '0')}-${valor.month.toString().padLeft(2, '0')}-${valor.day.toString().padLeft(2, '0')}';

    final response = await _client.get(
      _uri('/b3/events/calendar', {
        'date_from': data(inicioProximoMes),
        'date_to': data(fimJanela),
        'limit': '2000',
      }),
      headers: headers,
    ).timeout(const Duration(seconds: 30));

    final decoded = _parse(response);
    final dados = decoded['data'];
    if (dados is! Map<String, dynamic>) return <ProventoFuturo>[];
    final items = dados['items'];
    if (items is! List) return <ProventoFuturo>[];

    final tickers = quantidades.keys.map((e) => e.toUpperCase()).toSet();
    final permitidos = <String>{'dividendo', 'jcp', 'rendimento'};
    final resultado = <ProventoFuturo>[];

    for (final item in items.whereType<Map<String, dynamic>>()) {
      final ticker = (item['ticker'] ?? '').toString().toUpperCase();
      final tipo = (item['event_type'] ?? '').toString().toLowerCase();
      final pagamento = DateTime.tryParse((item['payment_date'] ?? '').toString());
      final valor = (item['value_per_share'] as num?)?.toDouble();

      if (!tickers.contains(ticker) ||
          !permitidos.contains(tipo) ||
          pagamento == null ||
          valor == null ||
          valor <= 0 ||
          pagamento.isBefore(inicioProximoMes)) {
        continue;
      }

      try {
        resultado.add(ProventoFuturo.fromJson(item));
      } catch (_) {
        // Ignora apenas registros com dados incompletos.
      }
    }

    resultado.sort((a, b) => a.dataPagamento.compareTo(b.dataPagamento));
    return resultado;
  }

  void dispose() => _client.close();
}
).hasMatch(codigo)) return 'Ação PN';
    if (RegExp(r'[5-8]
  final valor = classe.trim().toLowerCase();
  final categoria = grupo.trim().toLowerCase();

  if (valor == 'fii' ||
      valor.contains('imobili') ||
      categoria.contains('fii') ||
      categoria.contains('real_estate')) {
    return 'FII';
  }
  if (valor == 'acao' || valor == 'stock' || categoria == 'stock') {
    return 'Ação';
  }
  if (valor == 'unit') return 'Unit';
  if (valor == 'etf') return 'ETF';
  if (valor == 'bdr') return 'BDR';
  return classe.isEmpty ? 'Outro' : classe;
}

class AtivoCatalogo {
  const AtivoCatalogo({
    required this.ticker,
    required this.nome,
    required this.classe,
    this.precoFechamento,
  });

  final String ticker;
  final String nome;
  final String classe;
  final double? precoFechamento;

  factory AtivoCatalogo.fromJson(Map<String, dynamic> json) {
    final ticker = (json['ticker'] ?? '').toString().toUpperCase();
    final classeBase = _normalizarClasse(
      (json['asset_class'] ?? '').toString(),
      (json['asset_group'] ?? '').toString(),
    );
    return AtivoCatalogo(
      ticker: ticker,
      nome: (json['name'] ?? '').toString(),
      classe: _classificarAcao(ticker, classeBase),
      precoFechamento: (json['latest_close'] as num?)?.toDouble(),
    );
  }
}

class Cotacao {
  const Cotacao({
    required this.ticker,
    required this.nome,
    required this.preco,
    required this.variacaoPercentual,
    required this.horario,
    required this.estadoMercado,
    required this.dataPregao,
  });

  final String ticker;
  final String nome;
  final String horario;
  final String estadoMercado;
  final String dataPregao;
  final double preco;
  final double variacaoPercentual;

  factory Cotacao.fromJson(Map<String, dynamic> json) {
    return Cotacao(
      ticker: (json['ticker'] ?? '').toString().toUpperCase(),
      nome: (json['name'] ?? '').toString(),
      preco: (json['price'] as num?)?.toDouble() ?? 0,
      variacaoPercentual: (json['change_pct'] as num?)?.toDouble() ?? 0,
      horario: (json['as_of'] ?? '').toString(),
      estadoMercado: (json['market_state'] ?? '').toString().toLowerCase(),
      dataPregao: (json['session_date'] ?? '').toString(),
    );
  }
}


class ProventoFuturo {
  const ProventoFuturo({
    required this.ticker,
    required this.tipo,
    required this.dataPagamento,
    required this.valorPorAtivo,
    this.dataEx,
  });

  final String ticker;
  final String tipo;
  final DateTime dataPagamento;
  final double valorPorAtivo;
  final DateTime? dataEx;

  factory ProventoFuturo.fromJson(Map<String, dynamic> json) {
    return ProventoFuturo(
      ticker: (json['ticker'] ?? '').toString().toUpperCase(),
      tipo: (json['event_type'] ?? '').toString().toLowerCase(),
      dataPagamento: DateTime.parse((json['payment_date'] ?? '').toString()),
      valorPorAtivo: (json['value_per_share'] as num?)?.toDouble() ?? 0,
      dataEx: DateTime.tryParse((json['ex_date'] ?? '').toString()),
    );
  }

  String get descricao {
    switch (tipo) {
      case 'jcp':
        return 'Juros sobre capital próprio';
      case 'rendimento':
        return 'Rendimento';
      case 'dividendo':
        return 'Dividendo';
      default:
        return tipo.toUpperCase();
    }
  }
}

class FintayService {
  FintayService({http.Client? client})
      : _client = client ?? http.Client();

  static const String _baseUrl = 'https://api.fintay.com.br/v1';
  static const String _keyName = 'fintay_api_key';
  static const String _buildTimeApiKey = String.fromEnvironment('FINTAY_API_KEY');
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  final http.Client _client;

  Future<void> salvarChave(String chave) async {
    final valor = chave.trim();
    if (valor.isEmpty) {
      throw Exception('A chave da API não pode ficar vazia.');
    }
    await _storage.write(key: _keyName, value: valor);
  }

  Future<bool> possuiChave() async {
    final chave = await _storage.read(key: _keyName);
    return chave != null && chave.trim().isNotEmpty;
  }

  Future<void> removerChave() async {
    await _storage.delete(key: _keyName);
  }

  Future<Map<String, String>> _headers() async {
    final chaveSalva = await _storage.read(key: _keyName);
    final chave = _buildTimeApiKey.trim().isNotEmpty
        ? _buildTimeApiKey.trim()
        : (chaveSalva ?? '').trim();
    if (chave.isEmpty) {
      throw Exception('A chave da Fintay não foi configurada nesta versão do aplicativo.');
    }
    return {
      'X-API-Key': chave,
      'Accept': 'application/json',
    };
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$_baseUrl$path');
    return uri.replace(queryParameters: query);
  }

  Map<String, dynamic> _parse(http.Response response) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw Exception('Chave da Fintay inválida ou sem permissão.');
    }
    if (response.statusCode == 429) {
      throw Exception('Limite de consultas da Fintay atingido. Tente mais tarde.');
    }
    if (response.statusCode != 200) {
      throw Exception('Erro na Fintay. Código: ${response.statusCode}.');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['success'] != true) {
      throw Exception('A Fintay não confirmou a consulta.');
    }
    return decoded;
  }

  Future<List<AtivoCatalogo>> buscarAtivos(
    String termo, {
    String? classe,
    int pagina = 1,
  }) async {
    final headers = await _headers();
    final classes = classe == null || classe.isEmpty
        ? <String>['acao', 'unit', 'fii']
        : <String>[classe];

    final batches = await Future.wait(classes.map((type) async {
      final query = <String, String>{
        'search': termo.trim(),
        'asset_class': type,
        'page': '$pagina',
        'per_page': '100',
      };
      final response = await _client
          .get(_uri('/b3/tickers', query), headers: headers)
          .timeout(const Duration(seconds: 25));
      final data = _parse(response)['data'];
      if (data is! Map<String, dynamic>) return <AtivoCatalogo>[];
      final items = data['items'];
      if (items is! List) return <AtivoCatalogo>[];
      return items
          .whereType<Map<String, dynamic>>()
          .map(AtivoCatalogo.fromJson)
          .toList();
    }));

    final unique = <String, AtivoCatalogo>{};
    for (final list in batches) {
      for (final asset in list) {
        unique[asset.ticker] = asset;
      }
    }
    return unique.values.toList()
      ..sort((a, b) => a.ticker.compareTo(b.ticker));
  }

  Future<Set<String>> buscarTickersFii() async {
    final headers = await _headers();
    final response = await _client
        .get(
          _uri('/b3/tickers', {
            'asset_class': 'fii',
            'page': '1',
            'per_page': '500',
          }),
          headers: headers,
        )
        .timeout(const Duration(seconds: 25));

    final data = _parse(response)['data'];
    if (data is! Map<String, dynamic>) return <String>{};
    final items = data['items'];
    if (items is! List) return <String>{};

    return items
        .whereType<Map<String, dynamic>>()
        .map((item) => (item['ticker'] ?? '').toString().toUpperCase())
        .where((ticker) => ticker.isNotEmpty)
        .toSet();
  }

  Future<Map<String, Cotacao>> buscarCotacoes(List<String> tickers) async {
    final headers = await _headers();
    final symbols = tickers
        .map((ticker) => ticker.trim().toUpperCase())
        .where((ticker) => ticker.isNotEmpty)
        .toSet()
        .toList();

    final output = <String, Cotacao>{};
    for (var i = 0; i < symbols.length; i += 20) {
      final group = symbols.skip(i).take(20).join(',');
      final response = await _client
          .get(_uri('/live/quotes', {'tickers': group}), headers: headers)
          .timeout(const Duration(seconds: 25));
      final data = _parse(response)['data'];
      if (data is! List) continue;

      for (final item in data.whereType<Map<String, dynamic>>()) {
        final quote = Cotacao.fromJson(item);
        output[quote.ticker] = quote;
      }
    }
    return output;
  }


  Future<List<ProventoFuturo>> buscarProventosFuturos(
    Map<String, int> quantidades,
  ) async {
    if (quantidades.isEmpty) return <ProventoFuturo>[];

    final headers = await _headers();
    final hoje = DateTime.now();
    final inicioProximoMes = DateTime(hoje.year, hoje.month + 1, 1);
    final fimJanela = DateTime(hoje.year + 2, hoje.month, hoje.day);
    String data(DateTime valor) =>
        '${valor.year.toString().padLeft(4, '0')}-${valor.month.toString().padLeft(2, '0')}-${valor.day.toString().padLeft(2, '0')}';

    final response = await _client.get(
      _uri('/b3/events/calendar', {
        'date_from': data(inicioProximoMes),
        'date_to': data(fimJanela),
        'limit': '2000',
      }),
      headers: headers,
    ).timeout(const Duration(seconds: 30));

    final decoded = _parse(response);
    final dados = decoded['data'];
    if (dados is! Map<String, dynamic>) return <ProventoFuturo>[];
    final items = dados['items'];
    if (items is! List) return <ProventoFuturo>[];

    final tickers = quantidades.keys.map((e) => e.toUpperCase()).toSet();
    final permitidos = <String>{'dividendo', 'jcp', 'rendimento'};
    final resultado = <ProventoFuturo>[];

    for (final item in items.whereType<Map<String, dynamic>>()) {
      final ticker = (item['ticker'] ?? '').toString().toUpperCase();
      final tipo = (item['event_type'] ?? '').toString().toLowerCase();
      final pagamento = DateTime.tryParse((item['payment_date'] ?? '').toString());
      final valor = (item['value_per_share'] as num?)?.toDouble();

      if (!tickers.contains(ticker) ||
          !permitidos.contains(tipo) ||
          pagamento == null ||
          valor == null ||
          valor <= 0 ||
          pagamento.isBefore(inicioProximoMes)) {
        continue;
      }

      try {
        resultado.add(ProventoFuturo.fromJson(item));
      } catch (_) {
        // Ignora apenas registros com dados incompletos.
      }
    }

    resultado.sort((a, b) => a.dataPagamento.compareTo(b.dataPagamento));
    return resultado;
  }

  void dispose() => _client.close();
}
).hasMatch(codigo)) return 'Ação PNA/PNB';
    return 'Ação';
  }
  return classe;
}

String _normalizarClasse(String classe, String grupo) {
  final valor = classe.trim().toLowerCase();
  final categoria = grupo.trim().toLowerCase();

  if (valor == 'fii' ||
      valor.contains('imobili') ||
      categoria.contains('fii') ||
      categoria.contains('real_estate')) {
    return 'FII';
  }
  if (valor == 'acao' || valor == 'stock' || categoria == 'stock') {
    return 'Ação';
  }
  if (valor == 'unit') return 'Unit';
  if (valor == 'etf') return 'ETF';
  if (valor == 'bdr') return 'BDR';
  return classe.isEmpty ? 'Outro' : classe;
}

class AtivoCatalogo {
  const AtivoCatalogo({
    required this.ticker,
    required this.nome,
    required this.classe,
    this.precoFechamento,
  });

  final String ticker;
  final String nome;
  final String classe;
  final double? precoFechamento;

  factory AtivoCatalogo.fromJson(Map<String, dynamic> json) {
    final ticker = (json['ticker'] ?? '').toString().toUpperCase();
    final classeBase = _normalizarClasse(
      (json['asset_class'] ?? '').toString(),
      (json['asset_group'] ?? '').toString(),
    );
    return AtivoCatalogo(
      ticker: ticker,
      nome: (json['name'] ?? '').toString(),
      classe: _classificarAcao(ticker, classeBase),
      precoFechamento: (json['latest_close'] as num?)?.toDouble(),
    );
  }
}

class Cotacao {
  const Cotacao({
    required this.ticker,
    required this.nome,
    required this.preco,
    required this.variacaoPercentual,
    required this.horario,
    required this.estadoMercado,
    required this.dataPregao,
  });

  final String ticker;
  final String nome;
  final String horario;
  final String estadoMercado;
  final String dataPregao;
  final double preco;
  final double variacaoPercentual;

  factory Cotacao.fromJson(Map<String, dynamic> json) {
    return Cotacao(
      ticker: (json['ticker'] ?? '').toString().toUpperCase(),
      nome: (json['name'] ?? '').toString(),
      preco: (json['price'] as num?)?.toDouble() ?? 0,
      variacaoPercentual: (json['change_pct'] as num?)?.toDouble() ?? 0,
      horario: (json['as_of'] ?? '').toString(),
      estadoMercado: (json['market_state'] ?? '').toString().toLowerCase(),
      dataPregao: (json['session_date'] ?? '').toString(),
    );
  }
}


class ProventoFuturo {
  const ProventoFuturo({
    required this.ticker,
    required this.tipo,
    required this.dataPagamento,
    required this.valorPorAtivo,
    this.dataEx,
  });

  final String ticker;
  final String tipo;
  final DateTime dataPagamento;
  final double valorPorAtivo;
  final DateTime? dataEx;

  factory ProventoFuturo.fromJson(Map<String, dynamic> json) {
    return ProventoFuturo(
      ticker: (json['ticker'] ?? '').toString().toUpperCase(),
      tipo: (json['event_type'] ?? '').toString().toLowerCase(),
      dataPagamento: DateTime.parse((json['payment_date'] ?? '').toString()),
      valorPorAtivo: (json['value_per_share'] as num?)?.toDouble() ?? 0,
      dataEx: DateTime.tryParse((json['ex_date'] ?? '').toString()),
    );
  }

  String get descricao {
    switch (tipo) {
      case 'jcp':
        return 'Juros sobre capital próprio';
      case 'rendimento':
        return 'Rendimento';
      case 'dividendo':
        return 'Dividendo';
      default:
        return tipo.toUpperCase();
    }
  }
}

class FintayService {
  FintayService({http.Client? client})
      : _client = client ?? http.Client();

  static const String _baseUrl = 'https://api.fintay.com.br/v1';
  static const String _keyName = 'fintay_api_key';
  static const String _buildTimeApiKey = String.fromEnvironment('FINTAY_API_KEY');
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  final http.Client _client;

  Future<void> salvarChave(String chave) async {
    final valor = chave.trim();
    if (valor.isEmpty) {
      throw Exception('A chave da API não pode ficar vazia.');
    }
    await _storage.write(key: _keyName, value: valor);
  }

  Future<bool> possuiChave() async {
    final chave = await _storage.read(key: _keyName);
    return chave != null && chave.trim().isNotEmpty;
  }

  Future<void> removerChave() async {
    await _storage.delete(key: _keyName);
  }

  Future<Map<String, String>> _headers() async {
    final chaveSalva = await _storage.read(key: _keyName);
    final chave = _buildTimeApiKey.trim().isNotEmpty
        ? _buildTimeApiKey.trim()
        : (chaveSalva ?? '').trim();
    if (chave.isEmpty) {
      throw Exception('A chave da Fintay não foi configurada nesta versão do aplicativo.');
    }
    return {
      'X-API-Key': chave,
      'Accept': 'application/json',
    };
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$_baseUrl$path');
    return uri.replace(queryParameters: query);
  }

  Map<String, dynamic> _parse(http.Response response) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw Exception('Chave da Fintay inválida ou sem permissão.');
    }
    if (response.statusCode == 429) {
      throw Exception('Limite de consultas da Fintay atingido. Tente mais tarde.');
    }
    if (response.statusCode != 200) {
      throw Exception('Erro na Fintay. Código: ${response.statusCode}.');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['success'] != true) {
      throw Exception('A Fintay não confirmou a consulta.');
    }
    return decoded;
  }

  Future<List<AtivoCatalogo>> buscarAtivos(
    String termo, {
    String? classe,
    int pagina = 1,
  }) async {
    final headers = await _headers();
    final classes = classe == null || classe.isEmpty
        ? <String>['acao', 'unit', 'fii']
        : <String>[classe];

    final batches = await Future.wait(classes.map((type) async {
      final query = <String, String>{
        'search': termo.trim(),
        'asset_class': type,
        'page': '$pagina',
        'per_page': '100',
      };
      final response = await _client
          .get(_uri('/b3/tickers', query), headers: headers)
          .timeout(const Duration(seconds: 25));
      final data = _parse(response)['data'];
      if (data is! Map<String, dynamic>) return <AtivoCatalogo>[];
      final items = data['items'];
      if (items is! List) return <AtivoCatalogo>[];
      return items
          .whereType<Map<String, dynamic>>()
          .map(AtivoCatalogo.fromJson)
          .toList();
    }));

    final unique = <String, AtivoCatalogo>{};
    for (final list in batches) {
      for (final asset in list) {
        unique[asset.ticker] = asset;
      }
    }
    return unique.values.toList()
      ..sort((a, b) => a.ticker.compareTo(b.ticker));
  }

  Future<Set<String>> buscarTickersFii() async {
    final headers = await _headers();
    final response = await _client
        .get(
          _uri('/b3/tickers', {
            'asset_class': 'fii',
            'page': '1',
            'per_page': '500',
          }),
          headers: headers,
        )
        .timeout(const Duration(seconds: 25));

    final data = _parse(response)['data'];
    if (data is! Map<String, dynamic>) return <String>{};
    final items = data['items'];
    if (items is! List) return <String>{};

    return items
        .whereType<Map<String, dynamic>>()
        .map((item) => (item['ticker'] ?? '').toString().toUpperCase())
        .where((ticker) => ticker.isNotEmpty)
        .toSet();
  }

  Future<Map<String, Cotacao>> buscarCotacoes(List<String> tickers) async {
    final headers = await _headers();
    final symbols = tickers
        .map((ticker) => ticker.trim().toUpperCase())
        .where((ticker) => ticker.isNotEmpty)
        .toSet()
        .toList();

    final output = <String, Cotacao>{};
    for (var i = 0; i < symbols.length; i += 20) {
      final group = symbols.skip(i).take(20).join(',');
      final response = await _client
          .get(_uri('/live/quotes', {'tickers': group}), headers: headers)
          .timeout(const Duration(seconds: 25));
      final data = _parse(response)['data'];
      if (data is! List) continue;

      for (final item in data.whereType<Map<String, dynamic>>()) {
        final quote = Cotacao.fromJson(item);
        output[quote.ticker] = quote;
      }
    }
    return output;
  }


  Future<List<ProventoFuturo>> buscarProventosFuturos(
    Map<String, int> quantidades,
  ) async {
    if (quantidades.isEmpty) return <ProventoFuturo>[];

    final headers = await _headers();
    final hoje = DateTime.now();
    final inicioProximoMes = DateTime(hoje.year, hoje.month + 1, 1);
    final fimJanela = DateTime(hoje.year + 2, hoje.month, hoje.day);
    String data(DateTime valor) =>
        '${valor.year.toString().padLeft(4, '0')}-${valor.month.toString().padLeft(2, '0')}-${valor.day.toString().padLeft(2, '0')}';

    final response = await _client.get(
      _uri('/b3/events/calendar', {
        'date_from': data(inicioProximoMes),
        'date_to': data(fimJanela),
        'limit': '2000',
      }),
      headers: headers,
    ).timeout(const Duration(seconds: 30));

    final decoded = _parse(response);
    final dados = decoded['data'];
    if (dados is! Map<String, dynamic>) return <ProventoFuturo>[];
    final items = dados['items'];
    if (items is! List) return <ProventoFuturo>[];

    final tickers = quantidades.keys.map((e) => e.toUpperCase()).toSet();
    final permitidos = <String>{'dividendo', 'jcp', 'rendimento'};
    final resultado = <ProventoFuturo>[];

    for (final item in items.whereType<Map<String, dynamic>>()) {
      final ticker = (item['ticker'] ?? '').toString().toUpperCase();
      final tipo = (item['event_type'] ?? '').toString().toLowerCase();
      final pagamento = DateTime.tryParse((item['payment_date'] ?? '').toString());
      final valor = (item['value_per_share'] as num?)?.toDouble();

      if (!tickers.contains(ticker) ||
          !permitidos.contains(tipo) ||
          pagamento == null ||
          valor == null ||
          valor <= 0 ||
          pagamento.isBefore(inicioProximoMes)) {
        continue;
      }

      try {
        resultado.add(ProventoFuturo.fromJson(item));
      } catch (_) {
        // Ignora apenas registros com dados incompletos.
      }
    }

    resultado.sort((a, b) => a.dataPagamento.compareTo(b.dataPagamento));
    return resultado;
  }

  void dispose() => _client.close();
}
