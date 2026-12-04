# Rota Brasil — Arquitetura Técnica

Jogo de corrida em mundo aberto, inspirado em regiões brasileiras, feito em
**Godot 4.4+ (Forward+)** com **GDScript tipado**.

---

## 1. Princípios

| Princípio | Como aplicamos |
|---|---|
| Dados separados de lógica | Todo veículo é um `VehicleConfig` (`.tres`). Scripts só leem. |
| Sistemas independentes | Física, powertrain, câmera, HUD e mundo não se conhecem diretamente; a cena "orquestradora" liga as peças. |
| Comunicação por sinais | `gear_changed`, `vehicle_reset`, e (fases futuras) `checkpoint_passed`, `race_finished`, `money_changed`. |
| Mesma interface para jogador e IA | `VehicleInputSource` → `PlayerVehicleInput` hoje, `AIDriverInput` na Fase 4. O carro não sabe quem dirige. |
| Autoloads mínimos | Fase 1: só `InputBindings`. Depois: `GameState` (progressão/economia), `SaveSystem`, `AudioBus`. |
| Placeholders funcionais | Sem assets inexistentes: geometria procedural e shaders próprios até chegarem os modelos. |
| Física em tick fixo | 120 Hz + interpolação de física para render suave. |

---

## 2. Estrutura de diretórios

```
res://
├── assets/                    # modelos, texturas, áudio, fontes (vazios na Fase 1)
│   ├── vehicles/  environments/  textures/  audio/  ui/
├── docs/                      # esta documentação
├── resources/
│   └── vehicles/              # VehicleConfig .tres (um por carro)
├── scenes/
│   ├── camera/                # chase_camera.tscn
│   ├── vehicles/              # vehicle_base.tscn (+ variações por modelo no futuro)
│   ├── world/                 # test_track.tscn → open_world.tscn (Fase 3)
│   ├── ui/                    # driving_hud.tscn, menus
│   ├── races/  menus/  garage/   (Fases 4–5)
├── scripts/
│   ├── autoload/              # input_bindings.gd
│   ├── camera/                # chase_camera.gd
│   ├── physics/               # raycast_wheel.gd, surface_types.gd
│   ├── vehicle/
│   │   ├── input/             # vehicle_input_source.gd, player_vehicle_input.gd
│   │   ├── powertrain/        # vehicle_engine.gd, gearbox.gd, differential.gd, drivetrain.gd
│   │   ├── vehicle_config.gd  vehicle_catalog.gd  vehicle_controller.gd
│   ├── world/
│   │   ├── environment/       # world_lighting.gd (→ ciclo dia/noite)
│   │   ├── procedural/        # road_mesh_builder.gd
│   │   └── test_track/        # test_track.gd, test_track_builder.gd
│   ├── ui/hud/                # driving_hud.gd, tachometer.gd
│   ├── ai/  race/  progression/   (Fases 4–5)
└── shaders/
    ├── include/noise.gdshaderinc
    ├── road_asphalt.gdshader
    └── terrain_ground.gdshader
```

---

## 3. Estratégia de física veicular

Usamos **RigidBody3D + 4 RayCast3D** (rodas por raycast), não o `VehicleBody3D`
nativo. Motivo: o `VehicleBody3D` não expõe modelo de pneu, diferencial,
transmissão nem curva de torque — tudo que dá personalidade ao carro.

### Pipeline por tick (120 Hz), em `VehicleController._physics_process`

```
Entrada  →  Pedais/Ré automática  →  Direção (Ackermann + limite por velocidade)
   ↓
Suspensão (4×): raycast → compressão → mola + amortecedor (bump/rebound) + batente
   ↓
Barras estabilizadoras (transferem carga entre esquerda/direita)
   ↓
Aplica força de suspensão no ponto de contato  ⇒ transferência de massa emerge sozinha
   ↓
Powertrain: RPM ← rotação das rodas motrizes; motor (curva de torque + freio-motor
            + limitador) → câmbio (auto/manual, tempo de troca) → diferencial
            central (AWD) → diferenciais de eixo (aberto / LSD / travado)
   ↓
Freios: torque por eixo (balanço), freio de mão no eixo traseiro, ABS opcional
   ↓
Pneus (4×): força lateral (Pacejka simplificada: sin(C·atan(B·α)))
            força longitudinal (tração − freio − resistência ao rolamento)
            elipse de atrito (combina as duas e limita por μ·Fz)
            máquina de estados: aderindo / patinando (wheelspin) / travado
   ↓
Aerodinâmica: arrasto quadrático + downforce por eixo
```

### Por que isso dá a sensação certa

* **Peso e transferência de massa:** as forças de pneu e mola agem nos pontos de
  contato e o centro de massa é configurável (altura e % por eixo). Ao frear,
  a frente afunda e ganha carga → mais aderência na frente; ao acelerar, o contrário.
* **Diferença entre trações:** o torque só chega às rodas motrizes. Num RWD,
  acelerar forte consome a elipse de atrito traseira → a traseira escapa
  (sobre-esterço/drift). FWD tende a sair de frente; AWD divide pelo `awd_front_torque`.
* **Drift:** a curva de Pacejka cai depois do pico de ângulo de deriva, então a
  derrapagem se sustenta; patinagem ou freio de mão reduzem a força lateral
  disponível. Um "assist" de contraesterço libera o volante quando o carro está de lado.
* **Superfícies:** cada colisor tem `meta "surface"` (asfalto, terra, grama…)
  com aderência e resistência ao rolamento próprias; carros de rally têm
  `loose_surface_factor > 1`.

### Estabilidade numérica

* Tick de 120 Hz; força lateral em baixa velocidade usa um termo "estático"
  que zera o deslizamento sem oscilar.
* Rotação da roda só é integrada quando há patinagem; fora disso ela é
  cinematicamente igual à velocidade do solo (sem equação rígida).
* Amortecimento linear do Godot desligado (`DAMP_MODE_REPLACE` = 0) — o arrasto é nosso.

---

## 4. Sistemas e dependências

```
                ┌──────────────┐
                │ InputBindings│ (autoload: registra ações)
                └──────┬───────┘
                       │
┌───────────────┐   ┌──▼────────────────┐
│ VehicleConfig │◄──│ VehicleController │──► RaycastWheel ×4 ──► SurfaceTypes
│  (.tres)      │   │  (RigidBody3D)    │──► Drivetrain ─► VehicleEngine
└──────▲────────┘   └──▲─────┬──────────┘                 ├► Gearbox
       │               │     │ sinais                     └► Differential
VehicleCatalog         │     ▼
       │      VehicleInputSource (Player / IA)
       │               │
┌──────┴───────────────┴───────┐
│ Cena orquestradora           │──► ChaseCamera (lê o carro)
│ (TestTrack → OpenWorld)      │──► DrivingHud  (lê o carro)
│                              │──► TrackBuilder / WorldStreamer
└──────────────────────────────┘
```

Regras de dependência:
* `physics/` e `vehicle/` **não** dependem de `ui/`, `world/`, `race/`.
* `ui/` e `camera/` apenas **leem** estado do veículo.
* `race/` (Fase 4) observa o veículo por `Area3D` de checkpoint + sinais.
* `progression/` (Fase 5) modifica `VehicleConfig` via *upgrades* aplicados
  sobre uma cópia (`config.duplicate()`), nunca sobre o `.tres` original.

### Sistemas planejados

| Sistema | Responsabilidade | Fase |
|---|---|---|
| `VehicleController` + `RaycastWheel` | física do carro | 1 ✅ |
| `Drivetrain` (`VehicleEngine`, `Gearbox`, `Differential`) | motor, câmbio, diferencial | 1 (base) / 2 (refino) |
| `ChaseCamera` | câmera 3ª pessoa / capô | 1 ✅ |
| `DrivingHud` | velocímetro, conta-giros, debug | 1 ✅ / 6 |
| `VehicleVisual` | carrega o modelo glTF, deduz orientação/geometria pelas rodas, luzes, volante, pintura | 1.5 ✅ |
| `VehicleAudio` | motor (gravação + síntese por cilindros), pneus, piso, vento, impactos | 1.5 ✅ |
| `GraphicsManager` (autoload `GraphicsSettings`) | presets Baixo/Médio/Alto, FSR, sombras, detecção de GPU | 1.5 ✅ |
| `ImpostorVegetation` + `tools/impostor_baker.gd` | vegetação fotográfica por impostores, em chunks com distância de visibilidade | 1.5 ✅ |
| `DriftScorer` | pontuação de drift por ângulo × velocidade, combo e multiplicador | 2 ✅ |
| `StabilityControl` | ESC: freio seletivo por roda + corte de acelerador | 2 ✅ |
| `TireEffects` | marcas de pneu e fumaça/poeira | 2 ✅ |
| `TuningPanel` | ajustes do carro em tempo real | 2 ✅ |
| `WorldStreamer` | setores de 256 m, LOD, colisão e vegetação carregados em threads | 3 ✅ |
| `RoadNetwork` | estradas (Curve3D com perfil), carimbos de escavação, consultas para IA | 3 ✅ |
| `DayNightCycle` | sol/lua, céu, neblina, luzes noturnas | 3 ✅ |
| `WeatherSystem` | chuva, nublado, pista molhada | 6 |
| `TrafficManager` | spawn por proximidade, pool de veículos, IA de faixa | 4 |
| `AIDriverInput` | segue racing line, freia antes de curvas | 4 |
| `RaceEvent` / `Checkpoint` / `RaceDirector` | modalidades, cronômetro, classificação | 4 |
| `GameState` / `Economy` / `SaveSystem` | dinheiro, XP, garagem, save | 5 |
| `UpgradeSystem` / `Garage` | peças, pintura, tunagem | 5 |

---

## 5. Plano por fases

### FASE 1 — Protótipo de direção ✅ (esta entrega)
- Projeto, input (teclado + controle), física de 4 rodas por raycast.
- Suspensão independente, barras estabilizadoras, transferência de massa.
- Motor com curva de torque, câmbio automático/manual, diferencial, RWD/FWD/AWD.
- ABS e controle de tração opcionais, freio de mão.
- 3 carros (esportivo, superesportivo, rally) trocáveis em tempo real.
- Pista de testes procedural: circuito de ~2,6 km com elevação, skidpad,
  área de terra com lombadas, rampas, slalom, vegetação instanciada.
- Câmera de perseguição (2 distâncias + capô), FOV dinâmico.
- HUD com conta-giros e painel de telemetria (F3).

### FASE 2 — Veículo avançado ✅
- Áudio de motor (gravação + síntese por cilindros), pneus, piso, vento, impactos.
- Embreagem com acoplamento progressivo e "clutch kick" (inércia do motor → torque).
- LSD sensível à diferença de rotação; ESC por erro de guinada (modelo bicicleta).
- `DriftScorer`: combo, multiplicador, tolerância, perda por batida/rodada.
- `TireEffects`: marcas de pneu (MultiMesh em anel) e fumaça/poeira (GPUParticles3D).
- `TuningPanel` (Tab): suspensão, estabilizadoras, altura, freio, diferencial, AWD,
  esterço e relação final, aplicados em tempo real sobre a cópia da config do carro.

### FASE 3 — Mundo aberto ✅
- `WorldLayout` (dados), `HeightField` (relevo + máscaras de bioma, thread-safe),
  `RoadNetwork` (perfil com inclinação máxima, entroncamentos nivelados, carimbos por setor).
- `TerrainChunkBuilder` (malha com saias + pesos de material na cor do vértice) e
  `WorldStreamer` (64 setores simplificados sempre + detalhados/colisão/grama perto, em
  WorkerThreadPool). Colisão de terreno por trimesh (`TerrainChunkBody` informa o piso).
- `RoadVisualBuilder` (trechos de 128 m), `SettlementBuilder` + `BuildingMeshBuilder`
  (cidade inteira em 2 malhas), `DayNightCycle` (céu shader, lua, `night_amount` global).
- `PathFollowerInput` (pure pursuit + limite de velocidade por curvatura): base da IA.
- `DrivingSession`: base comum das cenas jogáveis (pista de testes e mundo aberto).
- Clima dinâmico fica para depois (com a Fase 6 de polimento).

### FASE 4 — Gameplay
- Eventos no mapa (Area3D de entrada), checkpoints, cronômetro, classificação.
- IA de corrida e tráfego com pool e limite de veículos ativos.

### FASE 5 — Progressão
- Economia, compra de carros, garagem 3D, pintura, upgrades que alteram o `VehicleConfig`.

### FASE 6 — Polimento
- HUD final + minimapa, menus, motion blur (pós-processo), otimização (LOD,
  occlusion culling), correção de bugs.
