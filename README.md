# Via Livre

GPS assistivo e colaborativo para pessoas com deficiência ou mobilidade reduzida
e para quem quer ajudá-las. Mostra, antes e durante o trajeto, como estão as
calçadas e travessias, com três níveis:

| Cor | Nível | Significado |
| --- | --- | --- |
| Verde | Regular | Sem obstáculos registrados |
| Laranja | Atenção | Dá para passar com cuidado |
| Vermelho | Inacessível | Não dá para passar |

Os níveis também usam ícones e tipos de linha diferentes (contínua, tracejada e
pontilhada), para não depender só da cor.

## Funcionalidades

- **Mapa com raio de cobertura** (250 m, 500 m, 750 m ou 1 km; padrão 500 m): mostra só o que
  está ao redor, acompanha a pessoa e prioriza o que está à frente.
- **Rotas acessíveis**: alternativas classificadas pelo perfil da pessoa, com
  aviso antecipado e opção de continuar ou desviar.
- **Feedback assistivo**: voz, vibração e sons configuráveis; texto ampliado e
  tema escuro de alto contraste.
- **Registro colaborativo**: gravar um trecho caminhando (com pausa, cancelar e
  comandos de voz) ou marcar um ponto; os detalhes (condições, nível, foto e
  descrição por texto ou voz) são preenchidos depois.
- **Validação coletiva**: "Esse problema ainda existe?" para quem passa perto;
  registros contestados ou sem confirmação recente ficam "possivelmente
  desatualizados".
- **Dois perfis**: quem quer ser guiado e quem quer ser guia (ou os dois, com
  troca de modo em um toque). Veja "Perfis" abaixo.
- **SOS**: botão flutuante para ligar a contatos de emergência ou ao SAMU.

## Ambiente local

- Flutter 3.47.6 e Dart 3.13.5
- Android SDK em `D:\Desenvolvimento\ferramentas\android-sdk`
- JDK 21 em `D:\Desenvolvimento\ferramentas\java\jdk-21.0.12.1+1`

## Comandos

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d chrome
```

Publicar as regras do Firestore (depois de revisar):

```powershell
firebase deploy --only firestore:rules
```

## Estrutura

```
lib/
  main.dart              App do cidadão
  admin_main.dart        Portal de moderação (entrypoint separado)
  data/queries.dart      Consultas Firestore compartilhadas
  models/                Níveis, tipos de problema, perfil, registros da comunidade
  services/              GPS, rotas (OSRM/Nominatim), voz, feedback, raio de cobertura
  state/app_state.dart   Estado global e preferências salvas no aparelho
  theme/                 Identidade violeta, cores dos indicadores, degradês
  widgets/               Componentes comuns, camadas do mapa, SOS, contribuição
  screens/               Telas (abertura, mapa, rota, navegação, registro, guias, perfil)
test/                    Testes de unidade e de widgets
firestore.rules          Regras de segurança
```

## Serviços externos

O projeto Firebase é `caminho-livre-mvp-20261120`.

1. **Authentication**: e-mail e senha. O modo visitante abre o app sem conta;
   contribuir exige conta.
2. **Cloud Firestore** (`southamerica-east1`): coleções `users`, `occurrences`
   (pontos), `segments` (trechos), `guides` e `guideRequests`. Registros novos
   entram como `publicada` e já aparecem no mapa; a moderação pode confirmar,
   ajustar o nível ou rejeitar.
3. **Fotos**: guardadas em `.../photo/main` como imagem compactada (até ~700 KB),
   sem Firebase Storage, para não depender do plano Blaze.
4. **Mapa, busca e rotas**: tiles do OpenStreetMap, Nominatim e OSRM públicos.
   Servem para desenvolvimento e testes; para produção é preciso um provedor ou
   servidores próprios, conforme as políticas de uso desses serviços.
5. **Calçadas e faixas de pedestres**: Overpass API do OpenStreetMap (servidor
   principal e dois espelhos, tentados em ordem; `OVERPASS_URL` troca por um
   próprio). Os servidores públicos ficam lotados com frequência; sem resposta,
   o trecho aparece só suavizado e o app tenta de novo depois de 2 minutos.

`android/local.properties` não deve ser enviado ao Git.

## Na rua

- **GPS com a tela apagada**: no Android, a gravação de trecho e a navegação
  usam um serviço em primeiro plano com notificação fixa ("Gravando o
  trecho" / "Navegando"). O GPS só fica ligado enquanto uma delas está ativa.
- **Sem internet**: registros vão primeiro para uma fila no aparelho
  (`lib/services/outbox.dart`) e são enviados quando há conexão: na hora, a
  cada minuto, ao reabrir o app ou em "Enviar agora" na tela Registrar. Um
  reenvio não duplica, porque o id do documento é criado no aparelho. O mapa
  usa o cache do Firestore para abrir sem sinal.
- **Desvio de trechos bloqueados**: se todas as rotas passam por um trecho
  vermelho, o app pede rotas extras por pontos ao lado do obstáculo e
  recomenda a que evita o bloqueio.
- **Servidores**: mapa, busca e rotas vêm de `lib/config/services_config.dart`
  e podem ser trocados sem mudar o código, por exemplo:

```powershell
flutter build apk --dart-define=TILE_URL="https://api.maptiler.com/maps/streets-v2/{z}/{x}/{y}.png?key=SUA_CHAVE" --dart-define=TILE_ATTRIBUTION="MapTiler © OpenStreetMap contributors" --dart-define=NOMINATIM_URL=https://seu-nominatim --dart-define=OSRM_URL=https://seu-osrm/route/v1/foot
```

## iPhone (PWA)

O app web pode ser instalado no iPhone: abra o endereço no Safari, toque em
Compartilhar > "Adicionar à Tela de Início". Limitações do Safari: sem vibração
e sem GPS com a tela apagada (por isso a tela fica acesa durante a gravação e a
navegação). A voz começa a funcionar depois do primeiro toque.

```powershell
flutter build web --release
firebase deploy --only hosting
```

## Visual do mapa de caminhada

- **Rota no estilo de navegação** (`RouteLayer` em
  `lib/widgets/map_layers.dart`): linha grossa e contínua com contorno escuro e
  miolo branco; no meio, a faixa do nível de cada parte (contínua, tracejada ou
  pontilhada, como na legenda). O que já foi percorrido fica cinza.
- **Navegação** (`lib/screens/active_navigation_screen.dart`): mapa em tela
  cheia, zoom 18,5, que segue a pessoa e gira com a direção da caminhada ou
  deixa o norte para cima (botão Direção/Norte, guardado no aparelho). Faixa no
  topo com a seta, a distância e a rua da próxima manobra; painel embaixo com
  tempo restante, distância e horário de chegada; SOS fixo abaixo da faixa.
  Marcador com seta e círculo de precisão do GPS.
- **Recálculo automático**: fora da rota (40 m) por duas leituras seguidas, o
  app refaz a rota sozinho, no máximo uma vez a cada 20 s.
- **Trechos na calçada** (`lib/services/sidewalk_geometry.dart`): o traçado
  gravado é suavizado (média móvel e Douglas-Peucker). A partir do zoom 16,
  encaixa na calçada do OpenStreetMap quando ela está mapeada (até 8 m) ou vai
  para o lado da rua em que a pessoa andou, a meia largura da pista + 1,5 m do
  eixo (largura pelas etiquetas `width`, `lanes` ou tipo de via). De longe, é
  uma linha fina no traçado suavizado. Só o desenho muda: o registro gravado
  continua igual.
- **Faixas de pedestres** (`lib/services/street_data.dart`): símbolo listrado a
  partir do zoom 17 no mapa e, na navegação, as que ficam a até 12 m da rota.
- **Falta testar na rua**: o deslocamento depende de como cada rua está
  mapeada, e o desempenho com muitos trechos precisa ser conferido em celulares
  de entrada. O mapa padrão do OpenStreetMap quase não mostra calçadas; um
  provedor de tiles com detalhe de pedestres (`TILE_URL`) melhora o efeito.

## Mapa por região e relatório

- Cada registro guarda `geohash` (`lib/services/geohash.dart`). O mapa carrega
  só a região em volta da pessoa ou da área que ela está olhando
  (`RegionFeed` em `lib/data/queries.dart`), usando os índices de
  `firestore.indexes.json` (`firebase deploy --only firestore:indexes`).
- Registros antigos sem `geohash` não aparecem: use "Gerar índice de região"
  no portal de administração.
- Ao marcar um ponto ou gravar um trecho onde já existe registro, o app
  pergunta se é o mesmo problema e, se for, confirma o existente.
- `confirmCount`/`contestCount` contam os votos; as regras só deixam mudar
  junto com o voto da pessoa. "Recontar confirmações" no portal corrige os
  registros antigos.
- **Relatório para a prefeitura** (portal): problemas em aberto, vermelhos e
  mais confirmados primeiro, com "Copiar CSV".

## Privacidade e segurança

- **Dados de saúde** (condição, grau de dificuldade, auxílios) ficam só no
  aparelho. Só vão para `users/{uid}` se a pessoa ligar "Autorizo guardar na
  minha conta" no perfil assistivo; ao desligar, são apagados da conta.
- **Política de privacidade** em `lib/screens/privacy_policy_screen.dart`, aceita
  no cadastro (`privacyPolicyVersion` e `privacyAcceptedAt` no perfil). É um
  rascunho: precisa de revisão jurídica, do controlador e do e-mail do
  encarregado (`privacyContactEmail`) antes de ir para as lojas.
- **Seus dados** (Perfil): baixar uma cópia em JSON e excluir a conta, com a
  opção de apagar também os registros no mapa.
- **Limite de envios**: 20 registros por pessoa a cada 24 h, contado em
  `rateLimits/{uid}` e conferido pelas regras do Firestore no mesmo envio.

### Administrador por custom claim

```powershell
cd tool/admin
npm install
$env:GOOGLE_APPLICATION_CREDENTIALS = "C:\fora-do-repo\chave-conta-de-servico.json"
node set_admin_claim.mjs pessoa@exemplo.com
```

A chave da conta de serviço vem de Firebase Console > Configurações do projeto >
Contas de serviço, e nunca deve entrar no Git. Depois que a claim estiver ativa,
o e-mail fixo pode sair de `firestore.rules` e de `lib/admin_main.dart`.

## Portal de administração

```powershell
flutter run -t lib/admin_main.dart -d chrome
```

O acesso é liberado pela custom claim `admin: true` no token do usuário. Enquanto
a claim não for distribuída, a conta `edwardcastro2014@gmail.com` mantém acesso
pela regra de compatibilidade em `firestore.rules`.

### Fila de validação

O portal junta os envios do mesmo lugar (pontos a até 25 m, trechos que se
sobrepõem em 60%) e mostra primeiro os que têm mais apoio: cada envio e cada
"Ainda existe" contam um. Registros novos já aparecem no mapa como "aguardando
validação". Ao validar, o principal vira `confirmada` ("Validado" no app),
recebe as confirmações dos parecidos e eles saem do mapa como `duplicada`
(`mergedInto` aponta para o principal). Também dá para marcar como resolvido
ou rejeitar o grupo inteiro.

## Perfis: guiado e guia

No cadastro a pessoa escolhe "Ser guiado", "Ser guia" ou "As duas coisas"
(`UsageMode` em `lib/models/user_profile.dart`). O modo em uso (`AppRole`)
define o menu inferior e as telas:

| | Modo guiado | Modo guia |
| --- | --- | --- |
| Menu | Início, Guias, Registrar, Perfil | Início, Atendimentos, Registrar, Perfil |
| Mapa | busca e rotas pelo grau de dificuldade | só os indicadores, sem rotas |
| Alertas | voz, vibração e sons, ajustados ao perfil | na tela e no leitor de tela |
| Guias | guias de confiança, pedir ajuda, histórico e avaliação | pedidos (aceitar/recusar), disponibilidade e região, acompanhar trajeto, histórico e avaliações |

- Quem escolheu as duas coisas troca de modo no Perfil, no mapa ou no botão da
  barra superior. A escolha fica no aparelho.
- **Acompanhar trajeto**: com o pedido aceito, quem pediu pode ligar
  "Compartilhar minha localização com o guia" (`lib/services/location_share.dart`).
  A posição fica no pedido e é apagada ao desligar, concluir ou cancelar.
- **Avaliações**: depois de concluído, quem pediu dá de 1 a 5 estrelas uma vez.
  A nota entra no pedido e na média do guia (`ratingSum`/`ratingCount`) na
  mesma gravação, conferida pelas regras.
- **Guia verificado**: a equipe dá o selo no portal, em "Guias voluntários".

### Raios e busca de guias

- **Mapa**: 250 m, 500 m (padrão), 750 m ou 1 km. O raio limita o que o mapa
  mostra, os alertas antecipados e as perguntas "ainda existe?", e acompanha a
  pessoa. Raios salvos de versões antigas vão para a opção mais próxima.
- **Busca de guias**: sempre 1 km a partir de quem pede, qualquer que seja o
  raio do mapa (`rankGuides` em `lib/services/guide_service.dart`,
  `GuideFinder` em `lib/services/guide_finder.dart`). Ordem: guias de
  preferência (a qualquer distância), depois os mais próximos.
- **Ponto e raio do guia**: o guia define um ponto de atendimento (guardado
  arredondado, cerca de 100 m, com `geohash`) e até onde vai (250 m a 1 km).
  Só aparece para quem está dentro desse raio.
- **Pessoas que o guia acompanha** (`guideLinks/{guideId}_{personId}`): o guia
  convida alguém que já atendeu, a pessoa confirma, e qualquer um dos dois
  desfaz. Os pedidos dela chegam ao guia a qualquer distância.
- **Privacidade**: o pedido leva só a distância aproximada (`approxDistance`).
  Fora do raio, o guia vê a distância e o tempo a pé antes de aceitar. A
  posição exata só vai depois do aceite, se a pessoa compartilhar.

## Segurança dos atendimentos

Tudo funciona no plano gratuito do Firebase, sem servidor. O que depende de
servidor ou de empresa parceira está em "Limites" no fim desta seção.

### Encontro seguro

- **Fluxo do pedido**: `pendente` → `aceito` → `em_andamento` → `concluido`.
  `recusado`, `cancelado` e `encerrado` (por segurança) terminam antes.
- **Código do encontro**: com o pedido aceito, o aparelho de quem pediu gera 4
  números (`guideRequests/{id}/private/meeting`, que só essa pessoa lê). O guia
  digita o código ao encontrar a pessoa. A tentativa é gravada antes
  (`startCode`, `codeTries`, no máximo 5) e só depois as regras conferem o
  código para passar a `em_andamento`. Quem pediu pode gerar outro código.
- **Telefone só depois do encontro**: o pedido não leva mais o telefone. O guia
  passa o dele ao iniciar; quem pediu passa o seu com um toque, se quiser.
- **Chat** (`guideRequests/{id}/messages`): só os dois leem, envio enquanto o
  pedido está aberto, até 500 caracteres. `SafetyFilter`
  (`lib/services/safety.dart`) marca pedidos de dinheiro, dados de banco,
  senhas, links e, antes do encontro, telefone ou redes sociais. Quem envia é
  avisado antes; quem recebe vê o alerta. O chat também não deixa enviar o
  código do encontro.
- **Lugar público**: o pedido diz se o ponto de encontro é público
  (`publicPlace`); o guia vê o aviso quando não é.
- **Encerrar por segurança**: os dois podem encerrar a qualquer momento, com o
  motivo (`endedBy`, `endReason`), sem penalidade. A posição é apagada.
- **SOS**: Polícia 190, SAMU 192, contatos de emergência e "Avisar contatos com
  minha localização" (SMS para todos os contatos ou WhatsApp, com o link do
  mapa).
- **Link do trajeto** (`liveShares/{token}`): durante o acompanhamento, quem
  pediu manda aos contatos um link (`/?acompanhar=token`) que abre o mapa sem
  login. O token tem 24 caracteres aleatórios, ninguém lista a coleção, e a
  posição sai do link quando o acompanhamento termina.
- **Parado há muito tempo**: se a pessoa fica mais de 10 minutos no mesmo
  lugar (25 m) durante o acompanhamento, o app pergunta "Está tudo bem?". Sem
  resposta em 1 minuto, abre o SOS e põe o link do trajeto em alerta.
- **Dicas de segurança** nos dois lados (`SafetyTips`).

### Denúncia, bloqueio e moderação

- **Denunciar** (`reports`): no menu ⋮ do pedido, do histórico e do chat.
  Motivo, descrição (pode ditar) e a opção de bloquear junto. Se cita um
  pedido, as regras exigem que as duas pessoas sejam as partes dele.
- **Bloquear** (`blocks/{quem}_{bloqueado}`): o guia some da lista de quem
  bloqueou, os pedidos de quem o guia bloqueou não aparecem, e as regras
  barram novos pedidos e mensagens entre os dois. Desbloquear em Perfil >
  Pessoas bloqueadas.
- **Medidas em degraus** (`moderation/{uid}`, só a equipe grava):
  advertência, suspensão de 7 dias e banimento. Suspensos e banidos não pedem
  ajuda, não aceitam pedidos, não enviam mensagens e não ficam disponíveis
  como guia. A pessoa vê a medida e o motivo no app.
- **Portal**: "Denúncias" lista as abertas com a conversa do pedido e as
  medidas; "Contas com sinais de alerta" soma denúncias, cancelamentos e
  acompanhamentos encerrados pela outra parte.

### Verificação de identidade

- **Guias**: em Atendimentos > Disponibilidade, o guia envia a foto de um
  documento e uma selfie (`verifications/{uid}` e `images/{documento,selfie}`,
  até 750 KB cada, no próprio Firestore). Só a equipe vê as fotos.
- **Revisão manual** no portal ("Verificação de identidade"): a equipe compara
  rosto e nome e aprova ou recusa com motivo. A decisão dá ou tira o selo
  (`guides.verified`) e apaga as fotos na mesma gravação.
- **Sem selo, sem atendimento**: o perfil de guia nasce indisponível, as regras
  só deixam ficar disponível com `verified` e a busca de guias ignora quem não
  tem o selo. Guias antigos sem selo somem da busca até serem verificados.
- **Quem pede ajuda**: confirma o e-mail em Perfil > Segurança e conta (link
  gratuito do Firebase).

### Avaliação mútua e confiança

- **O guia avalia quem acompanhou**: no histórico, uma vez por pedido
  concluído (`guideRating`). A nota entra no resumo `people/{uid}` na mesma
  gravação, conferida pelas regras. Outros guias veem a média, a quantidade e
  se o e-mail está confirmado (`emailVerified` só vale se bater com o login).
- **Guia confiável**: selo para guia verificado, com a foto de perfil
  conferida pela equipe, 5 avaliações ou mais e média de 4,5 ou mais.
- **Guia novo** (menos de 3 avaliações): só aceita encontros em lugar público
  (conferido pelas regras) e uma pessoa por vez (conferido no app).
- **Termos de uso** em Perfil (rascunho; precisa de revisão jurídica).

## Edição de perfil

Em Perfil, os botões "Foto de perfil", "Nome e contatos" e "O que os outros
veem", o cartão de perfil completo e "Seus dados, explicados".

- **Foto de perfil** (opcional): câmera ou galeria. O app recorta em quadrado
  (um pouco acima do centro), reduz para 480 px e comprime até 150 KB
  (`profilePhotos/{uid}`, só a pessoa e a equipe leem). A outra parte de um
  pedido vê uma cópia em `guideRequests/{id}/photos/{uid}`, e as regras só
  liberam com o pedido aceito ou em andamento e sem bloqueio entre os dois.
  Tocar na foto amplia e permite "Denunciar foto"; no portal, a denúncia de
  foto tem o botão "Remover a foto".
- **Foto e selfie**: na verificação de identidade, o portal mostra documento,
  selfie e foto de perfil lado a lado. "Aprovar: foto de perfil confere" grava
  `guides.photoVerified`, que entra no selo de confiança. Trocar ou tirar a
  foto desfaz a conferência (as regras exigem isso na mesma gravação), e o
  guia pode mandar outra selfie.
- **Nome e contatos**: cada troca pede a senha. Nome e nome social mudam no
  máximo a cada 30 dias, o telefone a cada 7. As regras só aceitam a troca com
  um registro em `users/{uid}/history` na mesma gravação (`lastChangeId`), e
  guia verificado que troca o nome real perde o selo e fica indisponível até
  se verificar de novo.
- **E-mail**: o Firebase manda um link para o e-mail novo
  (`verifyBeforeUpdateEmail`) e avisa o antigo, com um link para desfazer.
- **Aviso de alterações**: nome, telefone ou e-mail trocados nos últimos 7
  dias aparecem num aviso no Perfil, com a lista em "Nome e contatos". A
  equipe vê o histórico pela denúncia ("Histórico do perfil").
- **Nome social**: os outros veem o nome social (pedidos, perfil de guia,
  convites); o nome completo fica na conta e na verificação.
- **O que os outros veem**: foto nos acompanhamentos, resumo de
  acessibilidade nos pedidos e, para guias, avaliações e região no cartão
  (`hideRatings`, `hideRegion`; as notas continuam valendo na busca).
- **Contatos de emergência**: "Testar" abre o SMS ou o WhatsApp com uma
  mensagem de teste pronta, e a data do teste fica salva no aparelho.
- **LGPD**: "Baixar meus dados" gera um arquivo `.json` (download no
  navegador, compartilhamento no celular), agora com a foto e o histórico; a
  exclusão de conta apaga os dois.

### Limites (plano gratuito, sem servidor)

Ficam para quando houver servidor (plano Blaze), empresa parceira ou
orientação jurídica:

- Comparação automática de rosto com o documento e prova de vida.
- Verificação de telefone por SMS (inclusive o código ao trocar o telefone).
- Aviso por e-mail ou SMS ao contato antigo quando o nome ou o telefone mudam
  (hoje o aviso aparece no app; só a troca de e-mail avisa o endereço antigo).
- Detecção automática de rosto na foto de perfil (hoje: orientações e
  conferência pela equipe).
- Aviso automático aos contatos sem a pessoa tocar em nada (hoje o app abre o
  SMS ou o WhatsApp com a mensagem pronta).
- Alerta de desvio de rota (o app só percebe quando a pessoa fica parada).
- Consulta de antecedentes criminais.
- Impedir novo cadastro de quem foi banido usando documento ou telefone.
- Limite de acompanhamentos simultâneos nas regras (hoje só no app).
- Revisão jurídica dos termos de uso e da política de privacidade.
