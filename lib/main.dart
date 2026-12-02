import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'models/ativo.dart';
import 'services/fintay_service.dart';

void main()=>runApp(const CarteiraApp());

class CarteiraApp extends StatelessWidget {
  const CarteiraApp({super.key});
  @override Widget build(BuildContext context)=>MaterialApp(
    debugShowCheckedModeBanner:false,title:'CARTEIRA DE ATIVOS',
    theme:ThemeData(useMaterial3:true,brightness:Brightness.dark,scaffoldBackgroundColor:const Color(0xFF10161C),
      colorScheme:ColorScheme.fromSeed(seedColor:const Color(0xFF7893A8),brightness:Brightness.dark),
      cardTheme:const CardThemeData(color:Color(0xFF19232C),elevation:0)),
    home:const CarteiraPage());
}
class CarteiraPage extends StatefulWidget {
  const CarteiraPage({super.key});
  @override State<CarteiraPage> createState()=>_CarteiraPageState();
}
class _CarteiraPageState extends State<CarteiraPage> {
  final _service=FintayService();
  final _money=NumberFormat.currency(locale:'pt_BR',symbol:'R\$');
  List<Ativo> _ativos=[];
  bool _carregando=false;
  String? _erro;
  @override void initState(){super.initState();_carregar();}

  Future<void> _carregar() async {
    final p=await SharedPreferences.getInstance();
    final raw=p.getString('carteira_ativos');
    if(raw!=null){try{_ativos=(jsonDecode(raw) as List).map((e)=>Ativo.fromJson(e)).toList();}catch(_){}}
    if(mounted)setState((){});
    await _atualizarCotacoes();
  }
  Future<void> _salvar() async {
    final p=await SharedPreferences.getInstance();
    await p.setString('carteira_ativos',jsonEncode(_ativos.map((e)=>e.toJson()).toList()));
  }
  Future<void> _atualizarCotacoes() async {
    if(_ativos.isEmpty)return;
    setState(()=>_carregando=true);
    try{
      final cotacoes=await _service.buscarCotacoes(_ativos.map((e)=>e.ticker).toList());
      _ativos=_ativos.map((a){final c=cotacoes[a.ticker];return c==null?a:a.copyWith(nome:c.nome,cotacao:c.preco,variacao:c.variacaoPercentual);}).toList();
      await _salvar();_erro=null;
    }catch(e){_erro=e.toString();}
    if(mounted)setState(()=>_carregando=false);
  }
  Future<void> _adicionar() async {
    final busca=TextEditingController(),qtd=TextEditingController(text:'1'),pm=TextEditingController();
    List<AtivoCatalogo> resultados=[];bool buscando=false;String? erro;
    await showDialog(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      backgroundColor:const Color(0xFF19232C),title:const Text('Adicionar ativo'),
      content:SizedBox(width:420,child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:busca,decoration:const InputDecoration(labelText:'Buscar ação ou FII',hintText:'Ex.: PETR4, TRXF11')),
        const SizedBox(height:8),Row(children:[Expanded(child:TextField(controller:qtd,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Quantidade'))),const SizedBox(width:10),Expanded(child:TextField(controller:pm,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Preço médio')))]),
        const SizedBox(height:8),if(erro!=null)Text(erro!,style:const TextStyle(color:Colors.redAccent)),
        if(buscando)const LinearProgressIndicator(),
        Flexible(child:ListView(shrinkWrap:true,children:resultados.map((a)=>ListTile(title:Text(a.ticker),subtitle:Text(a.nome),trailing:Text(a.classe.toUpperCase()),onTap:()async{
          final quantidade=int.tryParse(qtd.text)??1;
          final preco=double.tryParse(pm.text.replaceAll(',','.'))??a.precoFechamento??0;
          final existente=_ativos.indexWhere((x)=>x.ticker==a.ticker);
          if(existente>=0){final old=_ativos[existente];final novaQtd=old.quantidade+quantidade;final novoPm=novaQtd==0?0:((old.quantidade*old.precoMedio)+(quantidade*preco))/novaQtd;_ativos[existente]=old.copyWith(quantidade:novaQtd,precoMedio:novoPm);}
          else{_ativos.add(Ativo(ticker:a.ticker,nome:a.nome,classe:a.classe,quantidade:quantidade,precoMedio:preco,cotacao:a.precoFechamento));}
          await _salvar();if(mounted)setState((){});if(ctx.mounted)Navigator.pop(ctx);
        })).toList())),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),FilledButton(onPressed:buscando?null:()async{
        refresh(()=>{buscando=true;erro=null;});
        try{final r=await _service.buscarAtivos(busca.text);refresh(()=>{resultados=r;buscando=false;});}
        catch(e){refresh(()=>{erro=e.toString();buscando=false;});}
      },child:const Text('Buscar'))],
    )));
    busca.dispose();qtd.dispose();pm.dispose();
  }
  @override void dispose(){_service.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final investido=_ativos.fold<double>(0,(s,a)=>s+a.totalInvestido);
    final patrimonio=_ativos.fold<double>(0,(s,a)=>s+a.patrimonio);
    return Scaffold(appBar:AppBar(title:const Text('CARTEIRA DE ATIVOS',style:TextStyle(fontWeight:FontWeight.w700,letterSpacing:1)),actions:[
      IconButton(onPressed:_carregando?null:_atualizarCotacoes,icon:_carregando?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.refresh))
    ]),
    floatingActionButton:FloatingActionButton.extended(onPressed:_adicionar,icon:const Icon(Icons.add),label:const Text('Adicionar')),
    body:RefreshIndicator(onRefresh:_atualizarCotacoes,child:ListView(padding:const EdgeInsets.all(16),children:[
      Row(children:[Expanded(child:_resumo('PATRIMÔNIO',_money.format(patrimonio))),const SizedBox(width:10),Expanded(child:_resumo('INVESTIDO',_money.format(investido)))]),
      if(_erro!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(_erro!,style:const TextStyle(color:Colors.redAccent))),
      const Padding(padding:EdgeInsets.only(top:24,bottom:8),child:Text('MEUS ATIVOS',style:TextStyle(fontWeight:FontWeight.bold,letterSpacing:1))),
      if(_ativos.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:42),child:Center(child:Text('Sua carteira está vazia.\nToque em Adicionar para buscar ações e FIIs.',textAlign:TextAlign.center,style:TextStyle(color:Colors.white60))))
      else ..._ativos.map((a)=>Card(child:ListTile(
        title:Text(a.ticker,style:const TextStyle(fontWeight:FontWeight.bold)),
        subtitle:Text('${a.nome}\n${a.quantidade} cotas/ações',maxLines:2,overflow:TextOverflow.ellipsis),
        isThreeLine:true,
        trailing:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.end,children:[
          Text(_money.format(a.cotacao??a.precoMedio),style:const TextStyle(fontWeight:FontWeight.bold)),
          Text(a.variacao==null?'—':'${a.variacao!.toStringAsFixed(2)}%',style:TextStyle(color:(a.variacao??0)>=0?Colors.lightGreenAccent:Colors.redAccent))
        ]),
        onLongPress:()async{final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text('Remover ${a.ticker}?'),content:const Text('O ativo será removido da carteira.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancelar')),TextButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Remover'))]));if(ok==true){_ativos.removeWhere((x)=>x.ticker==a.ticker);await _salvar();setState((){});}}
      )))
    ])));
  }
  Widget _resumo(String titulo,String valor)=>Expanded(child:Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:const Color(0xFF19232C),borderRadius:BorderRadius.circular(14)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(titulo,style:const TextStyle(fontSize:11,color:Colors.white60,letterSpacing:1)),const SizedBox(height:8),FittedBox(fit:BoxFit.scaleDown,child:Text(valor,style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)))
  ])));
}
