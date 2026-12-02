import 'package:flutter_test/flutter_test.dart';
import 'package:carteira_de_ativos/models/ativo.dart';

void main() {
  group('Ativo', () {
    test('calcula investimento, patrimônio e resultado', () {
      const ativo = Ativo(
        ticker: 'PETR4',
        nome: 'Petrobras PN',
        classe: 'acao',
        quantidade: 10,
        precoMedio: 30,
        cotacao: 35,
      );

      expect(ativo.totalInvestido, 300);
      expect(ativo.patrimonio, 350);
      expect(ativo.resultado, 50);
    });

    test('converte para JSON e recupera os dados', () {
      const original = Ativo(
        ticker: 'TRXF11',
        nome: 'TRX Real Estate',
        classe: 'fii',
        quantidade: 5,
        precoMedio: 100,
        cotacao: 105,
        variacao: 1.25,
      );

      final recuperado = Ativo.fromJson(original.toJson());

      expect(recuperado.ticker, original.ticker);
      expect(recuperado.nome, original.nome);
      expect(recuperado.classe, original.classe);
      expect(recuperado.quantidade, original.quantidade);
      expect(recuperado.precoMedio, original.precoMedio);
      expect(recuperado.cotacao, original.cotacao);
      expect(recuperado.variacao, original.variacao);
    });
  });
}
