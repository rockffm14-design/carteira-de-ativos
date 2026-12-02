import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class AtivoCatalogo {
  const AtivoCatalogo({required this.ticker, required this.nome, required this.classe, this.precoFechamento});
  final String ticker, nome, classe;
  final double? precoFechamento;
  factory AtivoCatalogo.fromJson(Map<String, dynamic> j) => AtivoCatalogo(
    ticker: (j['ticker'] ?? '').toString().toUpperCase(),
    nome: (j['name'] ?? '').toString(),
    classe: (j['asset_class'] ?? '').toString(),
    precoFechamento: (j['latest_close'] as num?)?.toDouble(),
  );
}
class Cotacao {
  const Cotacao({required this.ticker, required this.nome, required this.preco, required this.variacaoPercentual, required this.horario});
  final String ticker, nome, horario;
  final double preco, variacaoPercentual;
  factory Cotacao.fromJson(Map<String, dynamic> j) => Cotacao(
    ticker: (j['ticker'] ?? '').toString().toUpperCase(),
    nome: (j['name'] ?? '').toString(),
    preco: (j['price'] as num?)?.toDouble() ?? 0,
    variacaoPercentual: (j['change_pct'] as num?)?.toDouble() ?? 0,
    horario: (j['as_of'] ?? '').toString(),
  );
}
class FintayService {
  FintayService({http.Client? client, FlutterSecureStorage? storage})
      : _client = client ?? http.Client(),
        _storage = storage ?? const FlutterSecureStorage();
  static const String _baseUrl = 'https://api.fintay.com.br/v1';
  static const String _keyName = 'fintay_api_key';
  final http.Client _client;
  final FlutterSecureStorage _storage;

  Future<bool> temChave() async {
    final key = await _storage.read(key: _keyName);
    return key != null && key.trim().isNotEmpty;
  }
  Future<void> salvarChave(String key) async {
    if (key.trim().isEmpty) throw Exception('Digite sua chave da Fintay.');
    await _storage.write(key: _keyName, value: key.trim());
  }
  Future<void> removerChave() => _storage.delete(key: _keyName);
  Future<Map<String, String>> _headers() async {
    final key = await _storage.read(key: _keyName);
    if (key == null || key.trim().isEmpty) throw Exception('Configure sua chave da Fintay no ícone de chave.');
    return {'X-API-Key': key.trim(), 'Accept': 'application/json'};
  }
  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$_baseUrl$path').replace(queryParameters: query);

  Map<String, dynamic> _parse(http.Response response) {
    if (response.statusCode == 401 || response.statusCode == 403) throw Exception('Chave da Fintay inválida ou sem permissão.');
    if (response.statusCode == 429) throw Exception('Limite de consultas da Fintay atingido. Tente mais tarde.');
    if (response.statusCode != 200) throw Exception('Erro na Fintay. Status: ' + response.statusCode.toString());
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (body['success'] != true) throw Exception('A Fintay não confirmou a consulta.');
    return body;
  }

  Future<List<AtivoCatalogo>> buscarAtivos(String termo, {String? classe, int pagina = 1}) async {
    final classes = classe == null || classe.isEmpty ? <String>['acao', 'unit', 'fii'] : <String>[classe];
    final headers = await _headers();
    final batches = await Future.wait(classes.map((type) async {
      final query = {'search': termo.trim(), 'asset_class': type, 'page': '$pagina', 'per_page': '100'};
      final response = await _client.get(_uri('/b3/tickers', query), headers: headers).timeout(const Duration(seconds: 25));
      final data = _parse(response)['data'] as Map<String, dynamic>? ?? {};
      return (data['items'] as List<dynamic>? ?? []).whereType<Map<String, dynamic>>().map(AtivoCatalogo.fromJson).toList();
    }));
    final unique = <String, AtivoCatalogo>{};
    for (final list in batches) { for (final asset in list) { unique[asset.ticker] = asset; } }
    return unique.values.toList()..sort((a, b) => a.ticker.compareTo(b.ticker));
  }

  Future<Map<String, Cotacao>> buscarCotacoes(List<String> tickers) async {
    final symbols = tickers.map((e) => e.trim().toUpperCase()).where((e) => e.isNotEmpty).toSet().toList();
    final output = <String, Cotacao>{};
    final headers = await _headers();
    for (var i = 0; i < symbols.length; i += 20) {
      final group = symbols.skip(i).take(20).join(',');
      final response = await _client.get(_uri('/live/quotes', {'tickers': group}), headers: headers).timeout(const Duration(seconds: 25));
      final data = _parse(response)['data'] as List<dynamic>? ?? [];
      for (final item in data.whereType<Map<String, dynamic>>()) {
        final quote = Cotacao.fromJson(item);
        output[quote.ticker] = quote;
      }
    }
    return output;
  }
  void dispose() => _client.close();
}
