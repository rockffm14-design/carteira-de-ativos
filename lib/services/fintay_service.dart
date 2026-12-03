import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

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
    return AtivoCatalogo(
      ticker: (json['ticker'] ?? '').toString().toUpperCase(),
      nome: (json['name'] ?? '').toString(),
      classe: _normalizarClasse(
        (json['asset_class'] ?? '').toString(),
        (json['asset_group'] ?? '').toString(),
      ),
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

  void dispose() => _client.close();
}
