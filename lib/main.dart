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
  bool _acoesRecolhidas = false;
  bool _fiisRecolhidos = false;
  String? _erro;
  List<ProventoFuturo> _proventos = [];
  bool _carregandoProventos = false;
  bool _proventosCarregados = false;
  String? _erroProventos;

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
              : _classificarTicker(ativo.ticker, ativo.classe);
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
    final resultado = patrimonio - investido;
    final rentabilidade = investido == 0 ? 0.0 : (resultado / investido) * 100;
    final acoes = _ativos.where((ativo) => !_ehFii(ativo)).toList();
    final fiis = _ativos.where(_ehFii).toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: const Text(
          'CARTEIRA DE ATIVOS',
          style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1),
        ),
        actions: [
          IconButton(
            tooltip: _modoEdicao ? 'Concluir edição' : 'Editar ativos',
            onPressed: () => setState(() => _modoEdicao = !_modoEdicao),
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
        bottom: TabBar(
          onTap: (index) {
            if (index == 1) _atualizarProventos();
          },
          tabs: const [
            Tab(text: 'CARTEIRA', icon: Icon(Icons.account_balance_wallet_outlined)),
            Tab(text: 'DIVIDENDOS', icon: Icon(Icons.payments_outlined)),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _adicionar,
        icon: const Icon(Icons.add),
        label: const Text('Adicionar'),
      ),
      body: TabBarView(
        children: [
          RefreshIndicator(
        onRefresh: _atualizarCotacoes,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
          children: [
            Row(
              children: [
                _resumo('PATRIMÔNIO ATUAL', _money.format(patrimonio)),
                const SizedBox(width: 10),
                _resumo('INVESTIDO', _money.format(investido)),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFF19232C),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF293B4D)),
              ),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Icon(
                    resultado >= 0 ? Icons.trending_up : Icons.trending_down,
                    color: resultado >= 0
                        ? Colors.lightGreenAccent
                        : Colors.redAccent,
                  ),
                  Text(
                    'Resultado: ${_money.format(resultado)}',
                    style: TextStyle(
                      color: resultado >= 0
                          ? Colors.lightGreenAccent
                          : Colors.redAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Text('•', style: TextStyle(color: Colors.white54)),
                  const Text('Rentabilidade: '),
                  Text(
                    '${rentabilidade.toStringAsFixed(2).replaceAll('.', ',')}%',
                    style: TextStyle(
                      color: rentabilidade >= 0
                          ? Colors.lightGreenAccent
                          : Colors.redAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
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
            else ...[
              const SizedBox(height: 24),
              if (acoes.isNotEmpty) ...[
                _tituloCategoria(
                  'AÇÕES',
                  Icons.show_chart,
                  recolhida: _acoesRecolhidas,
                  quantidade: acoes.length,
                  onTap: () => setState(
                    () => _acoesRecolhidas = !_acoesRecolhidas,
                  ),
                ),
                if (!_acoesRecolhidas) ...[
                  const SizedBox(height: 8),
                  ...acoes.map(_construirCartaoAtivo),
                ],
              ],
              if (fiis.isNotEmpty) ...[
                const SizedBox(height: 20),
                _tituloCategoria(
                  'FIIs',
                  Icons.apartment,
                  recolhida: _fiisRecolhidos,
                  quantidade: fiis.length,
                  onTap: () => setState(
                    () => _fiisRecolhidos = !_fiisRecolhidos,
                  ),
                ),
                if (!_fiisRecolhidos) ...[
                  const SizedBox(height: 8),
                  ...fiis.map(_construirCartaoAtivo),
                ],
              ],
              const SizedBox(height: 24),
              _graficoDistribuicao(),
            ],
          ],
        ),
      ),
          _construirTelaProventos(),
        ],
      ),
      ),
    );
  }



  Future<void> _atualizarProventos() async {
    if (_carregandoProventos) return;
    if (mounted) {
      setState(() {
        _carregandoProventos = true;
        _erroProventos = null;
      });
    }

    try {
      final quantidades = <String, int>{
        for (final ativo in _ativos) ativo.ticker.toUpperCase(): ativo.quantidade,
      };
      final lista = await _service.buscarProventosFuturos(quantidades);
      if (!mounted) return;
      setState(() {
        _proventos = lista;
        _proventosCarregados = true;
        _carregandoProventos = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erroProventos = e.toString().replaceFirst('Exception: ', '');
        _carregandoProventos = false;
        _proventosCarregados = true;
      });
    }
  }

  Widget _construirTelaProventos() {
    final quantidades = <String, int>{
      for (final ativo in _ativos) ativo.ticker.toUpperCase(): ativo.quantidade,
    };
    final totalPrevisto = _proventos.fold<double>(
      0,
      (soma, provento) =>
          soma + provento.valorPorAtivo * (quantidades[provento.ticker] ?? 0),
    );
    final agrupados = <String, List<ProventoFuturo>>{};
    for (final provento in _proventos) {
      final chave =
          '${provento.dataPagamento.year}-${provento.dataPagamento.month.toString().padLeft(2, '0')}';
      agrupados.putIfAbsent(chave, () => []).add(provento);
    }
    final chaves = agrupados.keys.toList()..sort();
    const meses = [
      'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho',
      'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro',
    ];

    return RefreshIndicator(
      onRefresh: _atualizarProventos,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          const Text(
            'DIVIDENDOS A RECEBER',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Pagamentos anunciados a partir do próximo mês',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white60, fontSize: 12),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF19232C),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF293B4D)),
            ),
            child: Column(
              children: [
                const Text(
                  'TOTAL ESTIMADO A RECEBER',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                ),
                const SizedBox(height: 6),
                Text(
                  _money.format(totalPrevisto),
                  style: const TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_carregandoProventos)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_erroProventos != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF19232C),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Text(
                    _erroProventos!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _atualizarProventos,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Tentar novamente'),
                  ),
                ],
              ),
            )
          else if (!_proventosCarregados)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: FilledButton.icon(
                  onPressed: _atualizarProventos,
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: const Text('Buscar pagamentos futuros'),
                ),
              ),
            )
          else if (_proventos.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 30),
              child: Text(
                'Nenhum pagamento futuro anunciado foi encontrado para os ativos da sua carteira.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60),
              ),
            )
          else
            ...chaves.expand((chave) {
              final itens = agrupados[chave]!;
              final data = itens.first.dataPagamento;
              return <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: Text(
                    '${meses[data.month - 1].toUpperCase()} ${data.year}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF9DB8CC),
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
                ...itens.map((provento) {
                  final quantidade = quantidades[provento.ticker] ?? 0;
                  final total = provento.valorPorAtivo * quantidade;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 9),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF19232C),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: const Color(0xFF293B4D)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                provento.ticker,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            Text(
                              DateFormat('dd/MM/yyyy').format(provento.dataPagamento),
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        Text(
                          provento.descricao,
                          style: const TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${_money.format(provento.valorPorAtivo)} por ação/cota',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            Text(
                              '$quantidade ×',
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'VALOR ESTIMADO',
                                style: TextStyle(
                                  color: Colors.white60,
                                  fontSize: 10,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                            Text(
                              _money.format(total),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              ];
            }),
          if (_proventosCarregados && _proventos.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                'Valores estimados com a quantidade atual da carteira. Proventos ainda não anunciados não aparecem.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }

  Widget _graficoDistribuicao() {
    final ativosComValor = _ativos
        .where((ativo) => ativo.totalInvestido > 0)
        .toList()
      ..sort((a, b) => b.totalInvestido.compareTo(a.totalInvestido));
    final total = ativosComValor.fold<double>(0, (soma, ativo) => soma + ativo.totalInvestido);
    const cores = <Color>[
      Color(0xFF7893A8), Color(0xFF5BAA9A), Color(0xFFD6A65D),
      Color(0xFF9B83C7), Color(0xFFCE7D82), Color(0xFF6E9BCB),
      Color(0xFFB0A36B), Color(0xFF6FA7B5), Color(0xFFAA829E),
      Color(0xFF8DAB78),
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF19232C),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF293B4D)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Text('DISTRIBUIÇÃO DA CARTEIRA', textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, letterSpacing: 0.8)),
          const SizedBox(height: 18),
          if (total <= 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('Adicione ativos com preço médio para visualizar a distribuição.',
                textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)),
            )
          else ...[
            SizedBox(
              width: 220,
              height: 220,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: const Size(220, 220),
                    painter: _DistribuicaoPainter(
                      valores: ativosComValor.map((ativo) => ativo.totalInvestido).toList(),
                      cores: List<Color>.generate(ativosComValor.length, (index) => cores[index % cores.length]),
                    ),
                  ),
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('TOTAL APLICADO',
                      style: TextStyle(color: Colors.white60, fontSize: 10, letterSpacing: 0.7)),
                    const SizedBox(height: 5),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(_money.format(total),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
                  ]),
                ],
              ),
            ),
            const SizedBox(height: 18),
            ...List<Widget>.generate(ativosComValor.length, (index) {
              final ativo = ativosComValor[index];
              final percentual = ativo.totalInvestido / total * 100;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Container(width: 10, height: 10,
                    decoration: BoxDecoration(color: cores[index % cores.length], shape: BoxShape.circle)),
                  const SizedBox(width: 9),
                  Expanded(child: Text(ativo.ticker, style: const TextStyle(fontWeight: FontWeight.w600))),
                  Text(_money.format(ativo.totalInvestido), style: const TextStyle(color: Colors.white70)),
                  const SizedBox(width: 10),
                  SizedBox(width: 58, child: Text(
                    '${percentual.toStringAsFixed(1).replaceAll('.', ',')}%',
                    textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.bold))),
                ]),
              );
            }),
          ],
        ],
      ),
    );
  }

  bool _ehFii(Ativo ativo) {
    final classe = ativo.classe.trim().toLowerCase();
    return classe == 'fii' ||
        classe.contains('fundo imobili') ||
        classe.contains('real estate');
  }

  Widget _tituloCategoria(
    String titulo,
    IconData icone, {
    required bool recolhida,
    required int quantidade,
    required VoidCallback onTap,
  }) {
    return Material(
      color: const Color(0xFF19232C),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(icone, color: const Color(0xFF78B7F5), size: 26),
              const SizedBox(width: 10),
              Text(
                titulo,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '($quantidade)',
                style: const TextStyle(color: Colors.white60, fontSize: 13),
              ),
              const Spacer(),
              Icon(
                recolhida ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up,
                color: Colors.white70,
                size: 26,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _construirCartaoAtivo(Ativo ativo) {
    final variacao = ativo.variacao;
    final corVariacao = (variacao ?? 0) >= 0
        ? Colors.lightGreenAccent
        : Colors.redAccent;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Dismissible(
        key: ValueKey(ativo.ticker),
        direction: DismissDirection.endToStart,
        confirmDismiss: (_) => _confirmarRemocao(ativo),
        onDismissed: (_) => _excluirDeslizando(ativo),
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          decoration: BoxDecoration(
            color: Colors.redAccent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(Icons.delete, color: Colors.white),
        ),
        child: SizedBox(
          width: double.infinity,
          child: Card(
            margin: EdgeInsets.zero,
            color: const Color(0xFF19232C),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: _modoEdicao
                    ? Theme.of(context).colorScheme.primary
                    : const Color(0xFF293B4D),
                width: _modoEdicao ? 1.2 : 1,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _modoEdicao ? () => _editar(ativo) : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(
                        ativo.ticker,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _money.format(ativo.cotacao ?? ativo.precoMedio),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            variacao == null
                                ? '—'
                                : '${variacao >= 0 ? '+' : ''}${variacao.toStringAsFixed(2)}%',
                            style: TextStyle(
                              color: corVariacao,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (_textoStatusCotacao(ativo).isNotEmpty)
                            Text(
                              _textoStatusCotacao(ativo),
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 10,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }


  String _classificarTicker(String ticker, String classe) {
    final codigo = ticker.toUpperCase().trim();
    final classeAtual = _classeLegivel(classe);
    if (classeAtual.toLowerCase() == 'unit') return 'Unit';
    if (classeAtual.toLowerCase() == 'fii') return 'FII';
    if (classeAtual.toLowerCase() == 'ação') {
      if (codigo.endsWith('3')) return 'Ação ON';
      if (codigo.endsWith('4')) return 'Ação PN';
      if (RegExp(r'[5-8]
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
  }}


class _DistribuicaoPainter extends CustomPainter {
  const _DistribuicaoPainter({required this.valores, required this.cores});
  final List<double> valores;
  final List<Color> cores;

  @override
  void paint(Canvas canvas, Size size) {
    final total = valores.fold<double>(0, (soma, valor) => soma + valor);
    if (total <= 0 || valores.isEmpty) return;
    final centro = Offset(size.width / 2, size.height / 2);
    final raio = (size.shortestSide / 2) - 12;
    final pincel = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 19
      ..strokeCap = StrokeCap.butt;
    var inicio = -3.141592653589793 / 2;
    for (var i = 0; i < valores.length; i++) {
      final varredura = valores[i] / total * 2 * 3.141592653589793;
      pincel.color = cores[i % cores.length];
      canvas.drawArc(Rect.fromCircle(center: centro, radius: raio), inicio, varredura, false, pincel);
      inicio += varredura;
    }
  }

  @override
  bool shouldRepaint(covariant _DistribuicaoPainter oldDelegate) {
    if (oldDelegate.valores.length != valores.length || oldDelegate.cores.length != cores.length) return true;
    for (var i = 0; i < valores.length; i++) {
      if (oldDelegate.valores[i] != valores[i] || oldDelegate.cores[i] != cores[i]) return true;
    }
    return false;
  }
}
).hasMatch(codigo)) return 'Ação PNA/PNB';
    }
    return classeAtual;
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
  }}


class _DistribuicaoPainter extends CustomPainter {
  const _DistribuicaoPainter({required this.valores, required this.cores});
  final List<double> valores;
  final List<Color> cores;

  @override
  void paint(Canvas canvas, Size size) {
    final total = valores.fold<double>(0, (soma, valor) => soma + valor);
    if (total <= 0 || valores.isEmpty) return;
    final centro = Offset(size.width / 2, size.height / 2);
    final raio = (size.shortestSide / 2) - 12;
    final pincel = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 19
      ..strokeCap = StrokeCap.butt;
    var inicio = -3.141592653589793 / 2;
    for (var i = 0; i < valores.length; i++) {
      final varredura = valores[i] / total * 2 * 3.141592653589793;
      pincel.color = cores[i % cores.length];
      canvas.drawArc(Rect.fromCircle(center: centro, radius: raio), inicio, varredura, false, pincel);
      inicio += varredura;
    }
  }

  @override
  bool shouldRepaint(covariant _DistribuicaoPainter oldDelegate) {
    if (oldDelegate.valores.length != valores.length || oldDelegate.cores.length != cores.length) return true;
    for (var i = 0; i < valores.length; i++) {
      if (oldDelegate.valores[i] != valores[i] || oldDelegate.cores[i] != cores[i]) return true;
    }
    return false;
  }
}
