# Rota Brasil

Jogo de corrida em mundo aberto inspirado em regiões brasileiras — Godot 4.4+ (Forward+), GDScript tipado.

**Estado atual: Fase 3 concluída — mundo aberto (2 × 2 km) com ciclo dia/noite.** Arquitetura e plano completos em [docs/ARQUITETURA.md](docs/ARQUITETURA.md).

## Como rodar

1. Instale a **Godot 4.4 ou superior** (versão padrão, não a .NET).
2. Abra a Godot → *Importar* → selecione `project.godot` desta pasta.
3. Pressione **F5**. A cena principal é o mundo aberto (`scenes/world/open_world.tscn`).
   A pista de testes continua em `scenes/world/test_track.tscn` (abra e use F6).

A primeira abertura importa os recursos e compila shaders (alguns segundos).
Validado na Godot 4.7.2. A iluminação global SDFGI vem desligada (`use_sdfgi` no nó
`WorldLighting`): nesta pista ela superexpõe o asfalto e pesa em GPUs integradas.

## Testes automatizados

```bash
godot --headless --path . -s res://tests/drive_smoke_test.gd
```

Dirige cada carro do catálogo com um roteiro fixo e verifica: distribuição de peso parado,
0–100 km/h, frenagem até parar, curva em regime sem rodar e ausência de capotamento/NaN.

```bash
godot --headless --path . -s res://tests/drift_test.gd
```

Faz um drift no skidpad (freio de mão + contraesterço automático) com e sem assistências:
sem elas precisa pontuar, marcar o asfalto e soltar fumaça; com elas o ESC precisa segurar o carro.

```bash
godot --headless --path . -s res://tests/tuning_test.gd
```

Confere o menu de ajustes (aplica na roda física, "Restaurar padrão", `.tres` intacto).

```bash
godot --headless --path . --fixed-fps 120 -s res://tests/world_test.gd
```

Mundo aberto: tempo de montagem, terreno físico × calculado, degraus em entroncamentos e
dois trajetos inteiros com motorista automático (rodovia a 100 km/h e serra até o mirante),
medindo desvio da faixa e o carregamento/descarregamento de setores.
Sem `--headless`, também salva capturas em `tests/output/`.
`tests/render_probe.gd` tira uma captura da largada com variações de pós-processo.

## Controles

| Ação | Teclado | Controle (Xbox) |
|---|---|---|
| Acelerar / Frear | W / S (ou ↑ / ↓) | RT / LT |
| Ré (automático) | segure S parado | segure LT parado |
| Direção | A / D (ou ← / →) | analógico esquerdo |
| Freio de mão | Espaço | A |
| Câmbio auto/manual | M | clique no analógico esquerdo |
| Subir / descer marcha (manual) | E / Q | B / X |
| ABS / Controle de tração / Estabilidade (ESC) | B / T / G | — |
| Menu de ajustes do carro | Tab | Start |
| Trocar câmera | C | Y |
| Orbitar câmera | botão direito + mouse | analógico direito |
| Desvirar carro | R | Back/View |
| Voltar à largada | Backspace | — |
| Trocar carro | 1 / 2 / 3 | — |
| Telemetria / Ajuda | F3 / F1 | — |
| Qualidade gráfica (Baixo/Médio/Alto) | F2 | — |
| Hora do dia −1 h / +1 h | , / . | — |

## Gráficos e desempenho

O preset é escolhido automaticamente: em GPU integrada (Intel UHD/Iris) começa em **Médio**,
que renderiza a ~77% da resolução com upscaling **AMD FSR**, sombras de 4096 px e menos grama.
Medido numa Intel UHD 770 a 1600×900: **~55 FPS** (limitado a 60 pelo vsync). O HUD mostra o FPS.

## Assets reais

Carros do Sketchfab (CC BY), cenário da Poly Haven (CC0) e sons do OpenGameArt — autores e
licenças em [CREDITS.md](CREDITS.md). Para adicionar um carro: coloque o `.glb` em
`assets/vehicles/<nome>/`, crie um `.tres` com `visual_scene` e os nomes dos 4 nós de roda
(`wheel_nodes`, ordem FL, FR, RL, RR). Orientação, entre-eixos, bitola e raio das rodas
são lidos do próprio modelo. Para gerar vegetação a partir de um modelo pesado:

```bash
godot --path . -s res://tools/impostor_baker.gd -- res://assets/environments/<id>/<id>.gltf res://assets/environments/impostors/<id>.png 1024
```

## Carros

| # | Nome | Categoria | Tração | Destaque |
|---|---|---|---|---|
| 1 | Onça GT | Esportivo | RWD, LSD | equilibrado, sai de traseira com TCS desligado |
| 2 | Tempestade V12 | Superesportivo | AWD (30/70) | 690 N·m, muito downforce, ~380 km/h |
| 3 | Serra RX | Rally | AWD (45/55) | suspensão longa e macia, aderência extra na terra |

Para criar um carro: duplique um `.tres` em `resources/vehicles/`, ajuste os parâmetros
e adicione o caminho em `scripts/vehicle/vehicle_catalog.gd`.

## Mundo aberto (2 × 2 km)

| Região | O que tem |
|---|---|
| **Vila Esperança** (centro) | ruas com calçada, casas coloridas com telhado de barro, igreja, praça, postes |
| **Rodovia Vale Verde** | atravessa o mapa de oeste a leste; **Posto Vale Verde** no km inicial (spawn) |
| **Serra do Mirante** (norte) | estrada sinuosa subindo por um vale até o mirante a 118 m |
| **Mata e Lago Azul** (oeste) | morros com floresta densa, lago, estrada asfaltada contornando |
| **Cerrado** (sul) | terra vermelha, **Fazenda Boa Vista**, estrada de terra de laterita |
| **Polo Industrial** (leste) | galpões, silos, chaminé, contêineres |

* Terreno por **setores de 256 m**: todos existem em versão simplificada; perto do carro
  (380 m) entram malha detalhada, colisão e grama — gerados em threads, sem travadas.
* Estradas têm **perfil com inclinação máxima** (rodovia 6%, serra 10%) e o terreno é
  escavado/aterrado até elas; entroncamentos ficam nivelados.
* **Ciclo dia/noite** (1 dia = 24 min): pôr do sol, estrelas e lua, janelas que acendem,
  postes e faróis que ligam ao escurecer.
* Para crescer o mapa: `scripts/world/open_world/world_layout.gd` (tamanho, regiões,
  estradas, zonas planas, placas).

## Pista de testes

* **Circuito** (~2,6 km): reta de largada, subida até 20 m, crista com descida forte, grampo.
* **Skidpad** (oeste da largada): círculo de 45 m para testar limite de aderência e drift.
* **Área de terra** (sudoeste): lombadas e montes — suspensão e tração em piso solto.
* **Rampas** e **slalom de cones** ao lado da reta principal.

## Drift

Desligue **TCS (T)** e **ESC (G)**. Entre na curva, puxe o **freio de mão** com o pé
embaixo e solte: o "clutch kick" joga a traseira para fora. Segure o ângulo com
contraesterço e acelerador. A pontuação = ângulo × velocidade; encadear drifts sem
parar mais de 1,6 s aumenta o multiplicador (até ×5). Bater, rodar ou dar ré perde o combo.
O skidpad (oeste da largada) é o lugar ideal para treinar.
