class Ativo {
  const Ativo({required this.ticker, required this.nome, required this.classe, this.quantidade=0, this.precoMedio=0, this.cotacao, this.variacao});
  final String ticker, nome, classe;
  final int quantidade;
  final double precoMedio;
  final double? cotacao, variacao;
  double get totalInvestido => quantidade * precoMedio;
  double get patrimonio => quantidade * (cotacao ?? precoMedio);
  double get resultado => patrimonio - totalInvestido;
  Ativo copyWith({String? nome,String? classe,int? quantidade,double? precoMedio,double? cotacao,double? variacao}) => Ativo(
    ticker:ticker,nome:nome??this.nome,classe:classe??this.classe,quantidade:quantidade??this.quantidade,
    precoMedio:precoMedio??this.precoMedio,cotacao:cotacao??this.cotacao,variacao:variacao??this.variacao);
  Map<String,dynamic> toJson()=>{'ticker':ticker,'nome':nome,'classe':classe,'quantidade':quantidade,'precoMedio':precoMedio,'cotacao':cotacao,'variacao':variacao};
  factory Ativo.fromJson(Map<String,dynamic> j)=>Ativo(
    ticker:j['ticker'] as String,nome:j['nome'] as String? ?? '',classe:j['classe'] as String? ?? '',
    quantidade:(j['quantidade'] as num?)?.toInt() ?? 0,precoMedio:(j['precoMedio'] as num?)?.toDouble() ?? 0,
    cotacao:(j['cotacao'] as num?)?.toDouble(),variacao:(j['variacao'] as num?)?.toDouble());
}