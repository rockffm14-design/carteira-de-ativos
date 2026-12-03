import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/ativo.dart';
import 'services/fintay_service.dart';

void main() => runApp(const CarteiraApp());

class CarteiraApp extends StatelessWidget {
  const CarteiraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'CARTEIRA DE ATIVOS',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF10161C),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7893A8),
          brightness: Brightness.dark,
        ),
      ),
      home: const CarteiraPage(),
    );
  }
}

class CarteiraPage extends StatefulWidget {
  const CarteiraPage({super.key});

  @override
  State<CarteiraPage> createState() => _CarteiraPageState();
}

class _CarteiraPageState extends State<CarteiraPage> {
  final FintayService _service = FintayService();
  final NumberFormat _money =
      NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  List<Ativo> _ativos = [];
  bool _carregando = false;
  bool _modoEdicao = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('carteira_ativos');

    if (raw != null) {
      try {
        _ativos = (jsonDecode(raw) as List)
            .map((item) => Ativo.fromJson(item as Map<String, dynamic>))
            .toList();
      } catch (_) {
        _erro = 'Não foi possível carregar os ativos salvos.';
      }
    }

    if (_ativos.isNotEmpty) {
      try {
        final tickersFii = await _service.buscarTickersFii();
        _ativos = _ativos.map((ativo) {
          final classe = tickersFii.contains(ativo.ticker.toUpperCase())
              ? 'FII'
              : _classeLegivel(ativo.classe);
          return ativo.copyWith(classe: classe);
        }).toList();
        await _salvar();
      } catch (_) {
        // Mantém os dados locais caso a consulta de classificação falhe.
      }
    }

    if (mounted) setState(() {});
    if (_ativos.isNotEmpty) await _atualizarCotacoes();
  }

  Future<void> _salvar() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'carteira_ativos',
      jsonEncode(_ativos.map((ativo) => ativo.toJson()).toList()),
    );
  }

  Future<void> _atualizarCotacoes() async {
    if (_ativos.isEmpty) return;

    setState(() => _carregando = true);

    try {
      final cotacoes = await _service
          .buscarCotacoes(_ativos.map((ativo) => ativo.ticker).toList());

      _ativos = _ativos.map((ativo) {
        final cotacao = cotacoes[ativo.ticker];
        if (cotacao == null) return ativo;

        return ativo.copyWith(
          nome: cotacao.nome,
          cotacao: cotacao.preco,
          variacao: cotacao.variacaoPercentual,
          cotacaoAsOf: cotacao.horario,
          sessaoData: cotacao.dataPregao,
          estadoMercado: cotacao.estadoMercado,
        );
      }).toList();

      await _salvar();
      _erro = null;
    } catch (e) {
      _erro = e.toString().replaceFirst('Exception: ', '');
    }

    if (mounted) setState(() => _carregando = false);
  }

  Future<void> _adicionar() async {
    final busca = TextEditingController();
    final quantidadeController = TextEditingController(text: '1');
    final precoMedioController = TextEditingController();

    List<AtivoCatalogo> resultados = [];
    bool buscando = false;
    String? erro;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, refresh) {
            return AlertDialog(
              backgroundColor: const Color(0xFF19232C),
              title: const Text('Adicionar ativo'),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: busca,
                      decoration: const InputDecoration(
                        labelText: 'Buscar ação ou FII',
                        hintText: 'Ex.: PETR4, TRXF11',
                      ),
                      textCapitalization: TextCapitalization.characters,
                      onSubmitted: (_) async {
                        await _buscarNoCatalogo(
                          busca.text,
                          refresh,
                          (lista) => resultados = lista,
                          (valor) => buscando = valor,
                          (mensagem) => erro = mensagem,
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: quantidadeController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Quantidade',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: precoMedioController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Preço médio',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (erro != null)
                      Text(
                        erro!,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    if (buscando) const LinearProgressIndicator(),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: resultados.map((ativo) {
                          return ListTile(
                            title: Text(ativo.ticker),
                            subtitle: Text(ativo.nome),
                            trailing: Text(ativo.classe.toUpperCase()),
                            onTap: () async {
                              final quantidade =
                                  int.tryParse(quantidadeController.text) ?? 1;
                              final preco = double.tryParse(
                                    precoMedioController.text
                                        .replaceAll(',', '.'),
                                  ) ??
                                  ativo.precoFechamento ??
                                  0.0;

                              if (quantidade <= 0) {
                                refresh(() {
                                  erro = 'Informe uma quantidade maior que zero.';
                                });
                                return;
                              }

                              final existente = _ativos.indexWhere(
                                (item) => item.ticker == ativo.ticker,
                              );

                              if (existente >= 0) {
                                final antigo = _ativos[existente];
                                final novaQuantidade =
                                    antigo.quantidade + quantidade;
                                final novoPrecoMedio = novaQuantidade == 0
                                    ? 0.0
                                    : ((antigo.quantidade *
                                                antigo.precoMedio) +
                                            (quantidade * preco)) /
                                        novaQuantidade;

                                _ativos[existente] = antigo.copyWith(
                                  quantidade: novaQuantidade,
                                  precoMedio: novoPrecoMedio,
                                );
                              } else {
                                _ativos.add(
                                  Ativo(
                                    ticker: ativo.ticker,
                                    nome: ativo.nome,
                                    classe: ativo.classe,
                                    quantidade: quantidade,
                                    precoMedio: preco,
                                    cotacao: ativo.precoFechamento,
                                  ),
                                );
                              }

                              await _salvar();
                              if (mounted) setState(() {});
                              if (dialogContext.mounted) {
                                Navigator.pop(dialogContext);
                              }
                            },
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: buscando
                      ? null
                      : () async {
                          await _buscarNoCatalogo(
                            busca.text,
                            refresh,
                            (lista) => resultados = lista,
                            (valor) => buscando = valor,
                            (mensagem) => erro = mensagem,
                          );
                        },
                  child: const Text('Buscar'),
                ),
              ],
            );
          },
        );
      },
    );

    busca.dispose();
    quantidadeController.dispose();
    precoMedioController.dispose();
  }


  Future<void> _editar(Ativo ativo) async {
    final quantidadeController =
        TextEditingController(text: ativo.quantidade.toString());
    final precoMedioController =
        TextEditingController(text: ativo.precoMedio.toStringAsFixed(2));

    final salvar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Editar ${ativo.ticker}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: quantidadeController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Quantidade'),
            ),
            TextField(
              controller: precoMedioController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Preço médio'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );

    if (salvar == true) {
      final quantidade = int.tryParse(quantidadeController.text.trim());
      final precoMedio = double.tryParse(
        precoMedioController.text.trim().replaceAll(',', '.'),
      );

      if (quantidade == null || quantidade <= 0 ||
          precoMedio == null || precoMedio < 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Informe quantidade e preço médio válidos.'),
            ),
          );
        }
      } else {
        final indice = _ativos.indexWhere((item) => item.ticker == ativo.ticker);
        if (indice >= 0) {
          _ativos[indice] = ativo.copyWith(
            quantidade: quantidade,
            precoMedio: precoMedio,
          );
          await _salvar();
          if (mounted) setState(() {});
        }
      }
    }

    quantidadeController.dispose();
    precoMedioController.dispose();
  }

  Future<bool> _confirmarRemocao(Ativo ativo) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remover ${ativo.ticker}?'),
        content: const Text('O ativo será removido da carteira.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    return confirmar == true;
  }

  Future<void> _excluirDeslizando(Ativo ativo) async {
    _ativos.removeWhere((item) => item.ticker == ativo.ticker);
    await _salvar();
    if (mounted) setState(() {});
  }

  Future<void> _buscarNoCatalogo(
    String termo,
    StateSetter refresh,
    void Function(List<AtivoCatalogo>) definirResultados,
    void Function(bool) definirBuscando,
    void Function(String?) definirErro,
  ) async {
    if (termo.trim().isEmpty) {
      refresh(() {
        definirErro('Digite o código ou nome de uma ação ou FII.');
      });
      return;
    }

    refresh(() {
      definirBuscando(true);
      definirErro(null);
    });

    try {
      final lista = await _service.buscarAtivos(termo);
      refresh(() {
        definirResultados(lista);
        definirBuscando(false);
        if (lista.isEmpty) {
          definirErro('Nenhum ativo encontrado.');
        }
      });
    } catch (e) {
      refresh(() {
        definirErro(e.toString());
        definirBuscando(false);
      });
    }
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final investido = _ativos.fold<double>(
      0,
      (total, ativo) => total + ativo.totalInvestido,
    );
    final patrimonio = _ativos.fold<double>(
      0,
      (total, ativo) => total + ativo.patrimonio,
    );

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: const Text(
          'CARTEIRA DE ATIVOS',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
          ),
        ),
        actions: [
          IconButton(
            tooltip: _modoEdicao ? 'Concluir edição' : 'Editar ativos',
            onPressed: () {
              setState(() => _modoEdicao = !_modoEdicao);
            },
            icon: Icon(_modoEdicao ? Icons.check : Icons.edit),
          ),
          IconButton(
            onPressed: _carregando ? null : _atualizarCotacoes,
            icon: _carregando
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _adicionar,
        icon: const Icon(Icons.add),
        label: const Text('Adicionar'),
      ),
      body: RefreshIndicator(
        onRefresh: _atualizarCotacoes,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  _resumo('PATRIMÔNIO', _money.format(patrimonio)),
                  const SizedBox(width: 10),
                  _resumo('INVESTIDO', _money.format(investido)),
                ],
              ),
            ),
            if (_erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Center(
                  child: Text(
                    _erro!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
              ),
            const Padding(
              padding: EdgeInsets.only(top: 24, bottom: 8, left: 16, right: 16),
              child: Center(
                child: Text(
                'MEUS ATIVOS',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1,
                ),
              ),
              ),
            ),
            if (_ativos.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 42),
                child: Center(
                  child: Text(
                    'Sua carteira está vazia.\nToque em Adicionar para buscar ações e FIIs.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white60),
                  ),
                ),
              )
            else
              ..._ativos.map(
                (ativo) => Dismissible(
                  key: ValueKey(ativo.ticker),
                  direction: DismissDirection.endToStart,
                  confirmDismiss: (_) => _confirmarRemocao(ativo),
                  onDismissed: (_) => _excluirDeslizando(ativo),
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 20),
                    decoration: BoxDecoration(
                      color: Colors.redAccent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.delete, color: Colors.white),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: Card(
                    margin: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: _modoEdicao
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent,
                        width: _modoEdicao ? 1.2 : 0,
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _modoEdicao ? () => _editar(ativo) : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              ativo.ticker,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _money.format(ativo.cotacao ?? ativo.precoMedio),
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              ativo.variacao == null
                                  ? '—'
                                  : '${ativo.variacao!.toStringAsFixed(2)}%',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: (ativo.variacao ?? 0) >= 0
                                    ? Colors.lightGreenAccent
                                    : Colors.redAccent,
                              ),
                            ),
                            const SizedBox(height: 3),
                            if (_textoStatusCotacao(ativo).isNotEmpty)
                              Text(
                                _textoStatusCotacao(ativo),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 9,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }


  String _classeLegivel(String classe) {
    switch (classe.trim().toLowerCase()) {
      case 'acao':
      case 'ação':
      case 'stock':
        return 'Ação';
      case 'fii':
        return 'FII';
      case 'unit':
        return 'Unit';
      case 'etf':
        return 'ETF';
      case 'bdr':
        return 'BDR';
      default:
        return classe;
    }
  }

  String _textoStatusCotacao(Ativo ativo) {
    final horario = DateTime.tryParse(ativo.cotacaoAsOf ?? '');
    if (ativo.estadoMercado == 'closed') {
      return '';
    }
    if (horario != null) {
      return 'Atualizada ${DateFormat('HH:mm').format(horario.toLocal())}';
    }
    return 'Último preço salvo';
  }

  Widget _resumo(String titulo, String valor) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF19232C),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              titulo,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11,
                color: Colors.white60,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                valor,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
