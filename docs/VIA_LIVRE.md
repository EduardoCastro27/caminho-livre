# Via Livre: o que foi feito, como funciona e com que ferramentas

Documento de visão geral do projeto, em 11/12/2026. Os detalhes técnicos de
cada parte (coleções, regras, comandos) estão no [README](../README.md).

- **App publicado (web/PWA):** https://caminho-livre-mvp-20261120.web.app
- **Repositório:** github.com/EduardoCastro27/caminho-livre (branch `main`)
- **Projeto Firebase:** `caminho-livre-mvp-20261120`

---

## 1. O que é o app

O Via Livre é um GPS assistivo e colaborativo. Ele é feito para pessoas com
deficiência ou mobilidade reduzida e para quem quer ajudá-las. Antes e durante
o trajeto, o app mostra como estão as calçadas e as travessias:

| Cor | Nível | Significado | Linha no mapa |
| --- | --- | --- | --- |
| Verde | Regular | Sem obstáculos registrados | contínua |
| Laranja | Atenção | Dá para passar com cuidado | tracejada |
| Vermelho | Inacessível | Não dá para passar | pontilhada |

Cada nível tem também ícone e tipo de linha próprios, para que a informação
não dependa só da cor.

O app tem dois papéis:

- **Ser guiado:** a pessoa vê o mapa, busca rotas acessíveis para o seu perfil,
  recebe alertas por voz, vibração e som e pode pedir um guia voluntário.
- **Ser guia:** o voluntário fica disponível numa região, recebe pedidos,
  acompanha o trajeto da pessoa e é avaliado.

Quem escolhe as duas coisas troca de modo com um toque.

---

## 2. Como funciona, passo a passo

### 2.1 Abertura e entrada
1. Uma animação de abertura mostra um caminho que se abre, com trechos
   sinalizados e um ponto-guia. Ela dura cerca de 3 segundos e pode ser pulada
   com um toque. Quem pediu ao sistema menos animação vê uma versão curta.
2. A pessoa pode entrar como **visitante**, sem conta, só para ver o mapa. Para
   **criar conta** é preciso e-mail e senha.
3. No cadastro, a pessoa escolhe "Ser guiado", "Ser guia" ou "As duas coisas",
   preenche o perfil assistivo e aceita a política de privacidade.

### 2.2 Mapa e rotas
- O mapa mostra só o que está num raio de 250 m a 1 km (o padrão é 500 m).
  O raio acompanha a pessoa e dá prioridade ao que está à frente.
- A busca de endereço aceita nome de lugar ou CEP. As rotas a pé são
  classificadas pelo perfil da pessoa (grau de dificuldade e auxílios que
  usa).
- Se todas as rotas passam por um trecho vermelho, o app procura desvios ao
  lado do obstáculo e recomenda o que evita o bloqueio.
- A navegação segue o estilo dos apps de motorista:
  - o mapa ocupa a tela, acompanha a pessoa e gira com a direção da caminhada
    (ou fica com o norte para cima, à escolha);
  - a rota é uma linha grossa com contorno, com a faixa do nível no meio
    (contínua, tracejada ou pontilhada), e o que já foi percorrido fica cinza;
  - no topo aparece a próxima manobra com seta, distância e rua; embaixo, o
    tempo restante, a distância e o horário de chegada.
- O app avisa com antecedência sobre obstáculos e deixa a pessoa escolher
  entre continuar e desviar. Se ela sair do caminho, a rota é refeita sozinha.
  No Android, o GPS continua funcionando com a tela apagada.
- De perto, os trechos marcados aparecem na calçada: em cima dela quando está
  mapeada no OpenStreetMap, ou ao lado da rua, no lado em que a pessoa andou.
  As faixas de pedestres têm símbolo próprio.

### 2.3 Registro colaborativo
- Há duas formas de registrar: **gravar um trecho** caminhando (com pausa,
  cancelar e comandos de voz) ou **marcar um ponto**. Os detalhes podem ser
  preenchidos depois: condição, nível, foto e descrição por texto ou voz.
- Se já existe registro no mesmo lugar, o app pergunta se é o mesmo problema
  e, se for, só confirma o que já existe.
- Sem internet, o registro vai para uma fila no aparelho e é enviado quando a
  conexão volta, sem duplicar.
- Quem passa perto de um registro responde "Esse problema ainda existe?".
  Registros contestados ou sem confirmação recente aparecem como
  "possivelmente desatualizados".

### 2.4 Guias voluntários
- O pedido de ajuda passa por estes estados: **pendente → aceito → em
  andamento → concluído**. Ele também pode terminar antes como recusado,
  cancelado ou encerrado por segurança.
- A busca de guias cobre 1 km a partir de quem pede. Os guias de preferência
  aparecem primeiro, a qualquer distância. O guia só aparece para quem está
  dentro do raio de atendimento que ele definiu.
- Antes de aceitar, o guia vê só a distância aproximada. A posição exata só é
  enviada depois do aceite, e só se a pessoa ligar o compartilhamento.
- Depois de concluído, cada lado avalia o outro de 1 a 5 estrelas, uma vez por
  pedido.

### 2.5 Segurança dos atendimentos
- **Código do encontro:** o aparelho de quem pediu gera 4 números. O guia
  digita o código ao encontrar a pessoa, com no máximo 5 tentativas.
- **Telefone só depois do encontro.** Antes disso a conversa é pelo chat do
  pedido. O chat avisa quando aparecem pedidos de dinheiro, dados de banco,
  links ou, antes do encontro, contatos pessoais.
- **SOS:** Polícia 190, SAMU 192, contatos de emergência e envio da
  localização por SMS ou WhatsApp. Há também um **link do trajeto** que os
  contatos abrem sem login.
- **"Está tudo bem?"**: se a pessoa fica mais de 10 minutos parada durante o
  acompanhamento, o app pergunta. Sem resposta em 1 minuto, abre o SOS.
- **Denúncia e bloqueio**, com medidas em degraus aplicadas pela equipe:
  advertência, suspensão de 7 dias e banimento.
- **Verificação de identidade dos guias:** o guia envia documento e selfie, e
  a equipe confere manualmente. Só guia verificado fica disponível.
- **Selo "Guia confiável":** exige guia verificado, foto de perfil conferida,
  5 avaliações ou mais e média de 4,5 ou mais. **Guia novo**, com menos de 3
  avaliações, só aceita encontros em lugar público.

### 2.6 Perfil e dados pessoais
- **Foto de perfil**, opcional. É recortada e comprimida no aparelho. A outra
  parte de um pedido só vê a foto enquanto o pedido está aceito ou em
  andamento. A foto pode ser denunciada, e a equipe pode removê-la.
- **Nome, nome social, telefone e e-mail:**
  - toda troca pede a senha;
  - o nome pode mudar no máximo a cada 30 dias e o telefone a cada 7;
  - cada troca fica num histórico, e as trocas dos últimos 7 dias aparecem num
    aviso no Perfil;
  - a troca de e-mail é confirmada por link enviado ao endereço novo;
  - um guia verificado que troca o nome real precisa se verificar de novo.
- **O que os outros veem:** a pessoa decide se mostra a foto, o resumo de
  acessibilidade e, se for guia, as avaliações e a região.
- **Contatos de emergência** podem ser testados com uma mensagem pronta por
  SMS ou WhatsApp.
- **Perfil completo:** um indicador mostra a porcentagem e o que falta
  preencher.
- **LGPD:**
  - os dados de saúde ficam no aparelho, a menos que a pessoa autorize guardá-los
    na conta;
  - "Seus dados, explicados" diz para que serve cada informação;
  - "Baixar meus dados" gera um arquivo JSON;
  - a pessoa pode excluir a conta.

### 2.7 Portal de administração (equipe)
O portal é um app separado (`lib/admin_main.dart`) que a equipe roda
localmente no navegador. O acesso é só de administrador. Pelo portal, a equipe:

- valida os registros, com envios parecidos do mesmo lugar agrupados e os mais
  apoiados primeiro;
- gera um relatório para a prefeitura (CSV);
- avalia denúncias, com a conversa do pedido e o histórico do perfil;
- aplica medidas e acompanha as contas com sinais de alerta;
- confere identidades (documento, selfie e foto de perfil lado a lado);
- gerencia os guias voluntários.

### 2.8 Plataformas
- **Android:** app nativo, com GPS em segundo plano e notificação fixa.
- **Web / iPhone (PWA):** o site publicado pode ser instalado no iPhone pelo
  Safari, em "Adicionar à Tela de Início". O Safari não permite vibração nem
  GPS com a tela apagada, por isso a tela fica acesa durante a gravação e a
  navegação.

---

## 3. O que foi feito (linha do tempo)

| Data | Entrega |
| --- | --- |
| 20/11/2026 | MVP inicial (ainda com o nome Caminho Livre) |
| 26/11/2026 | Fluxo de contribuição mais robusto e consultas ao Firestore unificadas |
| 03/12/2026 | Repositório organizado, README e CI; GPS assistivo, mapa colaborativo e identidade visual violeta; publicação direta, validação coletiva e fotos |
| 04/12/2026 | LGPD (consentimento de saúde, seus dados, limite de envios); funcionamento na rua (GPS em segundo plano, fila offline, desvios); PWA para iPhone; mapa por região, sem duplicados, e relatório para a prefeitura; fila de validação no portal |
| 06/12/2026 | Perfis separados de guiado e guia; raios de 250 m a 1 km, guias por perto e pessoas que o guia acompanha |
| 07/12/2026 | Segurança: encontro com código, chat, SOS e link do trajeto; denúncia, bloqueio e moderação; verificação de identidade; avaliação mútua, selo de guia confiável e termos de uso |
| 07/12/2026 | O app passa a se chamar **Via Livre**, com ícone e animação de abertura novos |
| 09/12/2026 | Edição de perfil: foto, nome e contatos com histórico, perfil público, teste dos contatos de emergência e LGPD |
| 11/12/2026 | Visual do mapa de caminhada: rota no estilo de navegação, mapa que gira, faixa de instrução, recálculo automático, trechos na calçada e faixas de pedestres |

Situação atual:

- **Qualidade:** `flutter analyze` não aponta problemas e os 125 testes
  automáticos passam.
- **Publicado:** as regras do Firestore e o site estão no ar.
- **Falta testar** com uma conta real e em aparelhos reais: os fluxos de
  perfil, a foto aparecendo nos pedidos e o portal.

---

## 4. Arquitetura

O app roda inteiro no **plano gratuito do Firebase (Spark)**, sem servidor
próprio. A segurança fica nas **regras do Firestore** (`firestore.rules`): é
nelas que o banco confere permissões, limites e consistência de cada gravação.

```
Aparelho (Flutter: Android / Web)
 ├─ Firebase Authentication ...... login por e-mail e senha
 ├─ Cloud Firestore .............. dados, fotos (como blobs), chat, pedidos
 │    └─ firestore.rules ......... toda a lógica de segurança
 ├─ OpenStreetMap ................ tiles do mapa
 ├─ Nominatim .................... busca de endereços
 ├─ OSRM (routing.openstreetmap.de) rotas a pé
 ├─ Overpass (OpenStreetMap) ..... calçadas, ruas e faixas de pedestres
 ├─ ViaCEP ....................... busca por CEP
 └─ SMS / WhatsApp (wa.me) ....... SOS e testes de contato

Firebase Hosting ................. site/PWA publicado
Portal admin (local) ............. mesmo código, entrypoint lib/admin_main.dart
```

O código fica em `lib/`:

| Pasta | O que tem |
| --- | --- |
| `screens/` | telas |
| `widgets/` | componentes reutilizáveis |
| `services/` | GPS, rotas, voz, segurança, perfil, exportação |
| `models/` | dados do domínio |
| `state/` | estado global e preferências |
| `admin/` | seções do portal |
| `theme/` | identidade visual |

As fotos são guardadas como imagens compactadas dentro do próprio Firestore,
sem Firebase Storage, para não depender do plano pago.

---

## 5. Ferramentas usadas para construir o app

### 5.1 Linguagem e framework
- **Flutter 3.47** e **Dart 3.13**: um único código para Android e web.
- **Pacotes principais:**

| Pacote | Uso |
| --- | --- |
| `firebase_core`, `firebase_auth`, `cloud_firestore` | backend |
| `flutter_map`, `latlong2` | mapa |
| `geolocator` | GPS |
| `flutter_tts` | voz |
| `speech_to_text` | ditado e comandos de voz |
| `image_picker`, `image` | câmera, galeria, recorte e compressão de fotos |
| `share_plus`, `web` | exportar arquivos no celular e no navegador |
| `shared_preferences` | dados guardados no aparelho |
| `url_launcher` | ligações, SMS e WhatsApp |
| `http` | serviços de mapa, calçadas e CEP |
| `flutter_localizations` | português |

### 5.2 Backend e publicação
- **Firebase (plano Spark, gratuito):** Authentication, Cloud Firestore (região
  `southamerica-east1`) e Hosting.
- **Firebase CLI:** publica as regras e o site e confere as regras antes
  (`--dry-run`).
- **Node.js** (`tool/admin/set_admin_claim.mjs`): script que dá a permissão de
  administrador (custom claim).

### 5.3 Ambiente de desenvolvimento
- **Windows 11**, com PowerShell e Git Bash.
- **Android SDK** e **JDK 21**, para gerar o APK.
- **Git** e **GitHub**: os commits vão direto na `main`.
- **GitHub Actions** (`.github/workflows/ci.yml`): CI que roda análise e
  testes.
- **flutter_lints**, `flutter analyze` e `flutter test`: qualidade e testes,
  com 16 arquivos de teste de unidade e de widgets.
- **PowerShell com WPF:** gerou os ícones (Android, web, favicon e iPhone) a
  partir da imagem enviada.

### 5.4 Assistente de IA
- **Claude Code** (app desktop da Anthropic, modelo **Claude Opus**): o
  desenvolvimento foi feito em parceria com esse assistente. Ele escreveu e
  editou o código, rodou análise e testes, conferiu as regras, testou o app no
  navegador embutido e fez os commits.
- O dono do projeto definiu os requisitos, escolheu entre as alternativas,
  aprovou cada publicação (regras e site) e fez os logins com contas reais.

---

## 6. Limites atuais (sem servidor)

Estes itens dependem de servidor (plano Blaze), de uma empresa parceira ou de
orientação jurídica:

- comparação automática de rosto com o documento e prova de vida;
- verificação de telefone por SMS;
- aviso automático por e-mail ou SMS quando o nome ou o telefone mudam;
- detecção automática de rosto na foto de perfil;
- aviso automático aos contatos de emergência, sem a pessoa tocar em nada;
- alerta de desvio de rota;
- consulta de antecedentes criminais;
- impedir que quem foi banido volte a se cadastrar;
- limite de acompanhamentos simultâneos conferido pelas regras;
- revisão jurídica dos termos de uso e da política de privacidade.

Para produção também é preciso trocar os servidores públicos de mapa, busca e
rotas (OpenStreetMap, Nominatim, OSRM) por um provedor ou por servidores
próprios. Essa troca é feita por configuração, sem mudar o código.
