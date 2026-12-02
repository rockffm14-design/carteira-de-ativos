import 'dart:convert';
import 'package:http/http.dart' as http;

class AtivoCatalogo {
  const AtivoCatalogo({required this.ticker,required this.nome,required this.classe,this.precoFechamento});
  final String ticker,nome,classe;
  final double? precoFechamento;
  factory AtivoCatalogo.fromJson(Map<String,dynamic> j)=>AtivoCatalogo(
    ticker:(j['ticker']??'').toString(),nome:(j['name']??'').toString(),classe:(j['asset_class']??'').toString(),
    precoFechamento:(j['latest_close'] as num?)?.toDouble());
}
class Cotacao {
  const Cotacao({required this.ticker,required this.nome,required this.preco,required this.variacaoPercentual,required this.horario});
  final String ticker,nome,horario;
  final double preco,variacaoPercentual;
  factory Cotacao.fromJson(Map<String,dynamic> j)=>Cotacao(ticker:(j['ticker']??'').toString(),nome:(j['name']??'').toString(),
    preco:(j['price'] as num?)?.toDouble() ?? 0,variacaoPercentual:(j['change_pct'] as num?)?.toDouble() ?? 0,horario:(j['as_of']??'').toString());
}
class FintayService {
  FintayService({http.Client? client,String? proxyUrl}):_client=client??http.Client(),
    _proxyUrl=(proxyUrl??const String.fromEnvironment('FINTAY_PROXY_URL')).replaceAll(RegExp(r'/+$'),'');
  final http.Client _client;
  final String _proxyUrl;
  Uri _uri(String path,[Map<String,String>? query]){
    if(_proxyUrl.isEmpty) throw Exception('Servidor Fintay não configurado.');
    return Uri.parse('$_proxyUrl$path').replace(queryParameters:query);
  }
  Future<List<AtivoCatalogo>> buscarAtivos(String termo,{String? classe,int pagina=1}) async {
    final classes=classe==null || classe.isEmpty ? <String>['acao','unit','fii'] : <String>[classe];
    final respostas=await Future.wait(classes.map((tipo) async {
      final q=<String,String>{'search':termo.trim(),'asset_class':tipo,'page':'$pagina','per_page':'100'};
      final r=await _client.get(_uri('/b3/tickers',q)).timeout(const Duration(seconds:20));
      if(r.statusCode!=200) throw Exception('Falha na busca (${r.statusCode}).');
      final b=jsonDecode(r.body) as Map<String,dynamic>;
      if(b['success']!=true) throw Exception('A Fintay não confirmou a busca.');
      final d=b['data'] as Map<String,dynamic>? ?? {};
      return (d['items'] as List<dynamic>? ?? []).whereType<Map<String,dynamic>>().map(AtivoCatalogo.fromJson).toList();
    }));
    final unicos=<String,AtivoCatalogo>{};
    for(final lista in respostas){for(final ativo in lista){unicos[ativo.ticker]=ativo;}}
    return unicos.values.toList()..sort((a,b)=>a.ticker.compareTo(b.ticker));
  }
  Future<Map<String,Cotacao>> buscarCotacoes(List<String> tickers) async {
    final ts=tickers.map((e)=>e.trim().toUpperCase()).where((e)=>e.isNotEmpty).toSet().toList();
    final out=<String,Cotacao>{};
    for(var i=0;i<ts.length;i+=20){
      final r=await _client.get(_uri('/live/quotes',{'tickers':ts.skip(i).take(20).join(',')})).timeout(const Duration(seconds:20));
      if(r.statusCode!=200) throw Exception('Falha nas cotações (${r.statusCode}).');
      final b=jsonDecode(r.body) as Map<String,dynamic>;
      if(b['success']!=true) throw Exception('A Fintay não confirmou as cotações.');
      for(final item in (b['data'] as List<dynamic>? ?? []).whereType<Map<String,dynamic>>()){
        final c=Cotacao.fromJson(item);out[c.ticker]=c;
      }
    }
    return out;
  }
  void dispose()=>_client.close();
}