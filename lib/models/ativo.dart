class Ativo {
  const Ativo({
    required this.ticker,
    required this.nome,
    required this.classe,
    this.quantidade = 0,
    this.precoMedio = 0,
    this.cotacao,
    this.variacao,
    this.cotacaoAsOf,
    this.sessaoData,
    this.estadoMercado,
  });

  final String ticker;
  final String nome;
  final String classe;
  final int quantidade;
  final double precoMedio;
  final double? cotacao;
  final double? variacao;
  final String? cotacaoAsOf;
  final String? sessaoData;
  final String? estadoMercado;

  double get totalInvestido => quantidade * precoMedio;
  double get patrimonio => quantidade * (cotacao ?? precoMedio);
  double get resultado => patrimonio - totalInvestido;

  Ativo copyWith({
    String? nome,
    String? classe,
    int? quantidade,
    double? precoMedio,
    double? cotacao,
    double? variacao,
    String? cotacaoAsOf,
    String? sessaoData,
    String? estadoMercado,
  }) {
    return Ativo(
      ticker: ticker,
      nome: nome ?? this.nome,
      classe: classe ?? this.classe,
      quantidade: quantidade ?? this.quantidade,
      precoMedio: precoMedio ?? this.precoMedio,
      cotacao: cotacao ?? this.cotacao,
      variacao: variacao ?? this.variacao,
      cotacaoAsOf: cotacaoAsOf ?? this.cotacaoAsOf,
      sessaoData: sessaoData ?? this.sessaoData,
      estadoMercado: estadoMercado ?? this.estadoMercado,
    );
  }

  Map<String, dynamic> toJson() => {
        'ticker': ticker,
        'nome': nome,
        'classe': classe,
        'quantidade': quantidade,
        'precoMedio': precoMedio,
        'cotacao': cotacao,
        'variacao': variacao,
        'cotacaoAsOf': cotacaoAsOf,
        'sessaoData': sessaoData,
        'estadoMercado': estadoMercado,
      };

  factory Ativo.fromJson(Map<String, dynamic> json) => Ativo(
        ticker: json['ticker'] as String,
        nome: json['nome'] as String? ?? '',
        classe: json['classe'] as String? ?? '',
        quantidade: (json['quantidade'] as num?)?.toInt() ?? 0,
        precoMedio: (json['precoMedio'] as num?)?.toDouble() ?? 0,
        cotacao: (json['cotacao'] as num?)?.toDouble(),
        variacao: (json['variacao'] as num?)?.toDouble(),
        cotacaoAsOf: json['cotacaoAsOf'] as String?,
        sessaoData: json['sessaoData'] as String?,
        estadoMercado: json['estadoMercado'] as String?,
      );
}
