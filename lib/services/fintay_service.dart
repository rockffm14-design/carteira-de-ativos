import 'dart:convert';

import 'package:http/http.dart' as http;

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
      classe: (json['asset_class'] ?? '').toString(),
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
  });

  final String ticker;
  final String nome;
  final String horario;
  final double preco;
  final double variacaoPercentual;

  factory Cotacao.fromJson(Map<String, dynamic> json) {
    return Cotacao(
      ticker: (json['ticker'] ?? '').toString().toUpperCase(),
      nome: (json['name'] ?? '').toString(),
      preco: (json['price'] as num?)?.toDouble() ?? 0,
      variacaoPercentual: (json['change_pct'] as num?)?.toDouble() ?? 0,
      horario: (json['as_of'] ?? '').toString(),
    );
  }
}

class FintayService {
  FintayService({http.Client? client}) : _client = client ?? http.Client();

  // URL pública do Worker; não é uma chave nem uma credencial.
  static const String _proxyUrl =
      String.fromEnvironment('FINTAY_PROXY_URL');

  final http.Client _client;

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = _proxyUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (base.isEmpty) {
      throw Exception(
        'A API ainda não foi configurada. O endereço do serviço será '
        'adicionado depois da publicação do Worker.',
      );
    }
    final uri = Uri.parse('$base$path');
    return uri.replace(queryParameters: query);
  }

  Map<String, dynamic> _parse(http.Response response) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw Exception('A API recusou a consulta. Verifique a chave no servidor.');
    }
    if (response.statusCode == 429) {
      throw Exception('Limite de consultas atingido. Tente novamente mais tarde.');
    }
    if (response.statusCode == 503) {
      throw Exception('A API ainda não foi configurada no Cloudflare Worker.');
    }
    if (response.statusCode != 200) {
      throw Exception('Erro no serviço de cotações. Status: ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['success'] != true) {
      throw Exception('O serviço não confirmou a consulta.');
    }
    return decoded;
  }

  Future<List<AtivoCatalogo>> buscarAtivos(
    String termo, {
    String? classe,
    int pagina = 1,
  }) async {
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
          .get(_uri('/b3/tickers', query))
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

  Future<Map<String, Cotacao>> buscarCotacoes(List<String> tickers) async {
    final symbols = tickers
        .map((ticker) => ticker.trim().toUpperCase())
        .where((ticker) => ticker.isNotEmpty)
        .toSet()
        .toList();

    final output = <String, Cotacao>{};
    for (var i = 0; i < symbols.length; i += 20) {
      final group = symbols.skip(i).take(20).join(',');
      final response = await _client
          .get(_uri('/live/quotes', {'tickers': group}))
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
