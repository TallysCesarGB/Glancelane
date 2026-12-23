<div align="center">
  <img src="docs/icon.png" width="112" alt="Ícone do Glancelane">
  <h1>Glancelane</h1>
  <p><b>Projetos, board de issues e merge requests do GitLab em um widget nativo da Apple.</b></p>
  <p>Mac · iPhone · iPad · Apple Watch</p>
  <p><a href="README.md">English</a> · Português</p>
</div>

![Issues sendo arrastadas entre as baias](docs/board.gif)

*Glance* (bater o olho) + *lane* (baia): veja em que pé está o trabalho, e mova-o, sem abrir o navegador.

## O que ele faz

- **Projetos** de todas as contas do GitLab que você adicionar, com o número de merge requests que precisam de você.
- **Board de issues** com as baias do próprio projeto. Arraste os cards no app ou mova-os com um toque no widget.
- **Merge requests** agrupados como na página do GitLab. Vermelho indica mudanças pedidas e laranja indica comentário de quem revisou.
- **Filtros** por responsável, autor, label e milestone, além de busca por texto no app.
- **Notificações** quando alguém comenta nas suas issues e nos seus merge requests ou atribui uma issue a uma das suas contas.
- **Painel na mesa** do Mac: parecido com um widget, mas aceita arrastar e rolar.
- **App para Apple Watch** com projetos, board e merge requests. Gire a Digital Crown para trocar de tela e toque em uma issue para movê-la. As complicações contam os merge requests que precisam de você.
- **Qualquer GitLab com HTTPS**: gitlab.com ou servidor próprio, com várias contas ao mesmo tempo.

## Telas

| Filtrar e mover issues sem abrir o app | Merge requests que esperam por você |
| --- | --- |
| <img src="docs/widget.gif" width="380" alt="Filtro por label e mudança de baia no layout do widget"> | <img src="docs/merge-requests.png" width="520" alt="Merge requests agrupados por situação"> |

Cada tamanho reorganiza o conteúdo, no modo claro e no escuro:

![Widgets nos tamanhos pequeno, grande e extragrande](docs/widgets.png)

![Escolha de filtros no widget](docs/filters.png)

Todas as imagens usam os dados de exemplo que vêm no app.

## Tecnologias

| Tecnologia | Uso |
| --- | --- |
| **SwiftUI** | As mesmas telas no app, nos widgets e no painel da mesa |
| **WidgetKit** | Widgets da Tela de Início e da mesa em todos os tamanhos |
| **App Intents** | Botões que agem dentro do widget e opções de cada widget |
| **UserNotifications e BackgroundTasks** | Avisos e consultas em segundo plano no iPhone e no iPad |
| **Swift Concurrency** | Rede e atualização com `async`/`await` |
| **AppKit e UIKit** | O painel da mesa e o gesto de segurar e arrastar |
| **WatchConnectivity** | Envio das contas do iPhone para o Watch |
| **Keychain e App Groups** | Guarda do token e dados divididos entre app e widget |
| **Liquid Glass** | Controles a partir da versão 26 dos sistemas, com alternativa para as anteriores |

Não há dependências de terceiros.

## Como rodar

É preciso Xcode 16 ou mais recente e iOS/iPadOS 17, macOS 14 ou watchOS 10, ou mais recentes.

1. Clone o repositório e crie sua configuração local, que o Git ignora:

   ```sh
   cp Config/Local.example.xcconfig Config/Local.xcconfig
   ```

2. Em `Config/Local.xcconfig`, preencha `DEVELOPMENT_TEAM` com seu Team ID e `BUNDLE_PREFIX` com um identificador seu, como `br.com.seunome`.
3. Abra `Glancelane.xcodeproj` e rode o esquema **Glancelane**.
4. Adicione o widget **Board e MRs** à mesa ou à Tela de Início.

Sem conta cadastrada, tudo funciona com dados de exemplo.

### Instalar no Apple Watch

1. No relógio, ligue o **Modo de Desenvolvedor** em **Ajustes > Privacidade e Segurança**.
2. No Xcode, rode o esquema **GlancelaneWatch** no seu relógio. Mantenha-o desbloqueado e perto do Mac: na primeira vez, o Xcode copia arquivos de suporte, o que pode levar vários minutos.
3. Abra o Glancelane no iPhone e toque em **Buscar contas do iPhone** no relógio.

Com uma conta gratuita da Apple, o app Watch do iPhone não consegue instalá-lo; use o Xcode, como acima. Apps assinados com conta gratuita também vencem em 7 dias.

### Conectar o GitLab

Em **Contas**, informe o servidor e um token de acesso pessoal. O link da tela abre a página de tokens do GitLab com o escopo `api` marcado, necessário para mover issues.

O token fica no Keychain e só é enviado ao servidor daquela conta.

## Bom saber

- A Apple só permite botões e chaves dentro de widgets, por isso arrastar e rolar funcionam no app e no painel do Mac.
- Para trocar de tela deslizando no iPhone ou iPad, adicione três widgets do mesmo tamanho, escolha uma **Tela** diferente em cada um em **Editar Widget** e empilhe-os.
- As notificações valem para issues e merge requests em que você é autor ou responsável, e para os merge requests que você revisa. Seus próprios comentários não geram aviso. Para desligar, abra **Contas**.
- Não há servidor de push: o app consulta o GitLab a cada 2 minutos enquanto está aberto. No Mac, ele continua com a janela fechada, até você encerrá-lo. No iPhone e no iPad, o sistema decide quando consultar em segundo plano, então o aviso pode demorar.
- Para mostrar o painel do Mac, ligue **Mostrar na mesa** no app. Arraste pelo título ou pelas bordas para movê-lo; o botão direito muda o tamanho ou remove.
- Os widgets pedem dados novos a cada 30 minutos, mas o sistema decide a hora. O botão de atualizar busca na hora.
- O board exibido é o primeiro com listas no projeto ou no grupo acima dele, e só listas de labels aparecem.
- Em projetos grandes, são lidas até 200 issues abertas, mais até 200 das suas, e as 20 fechadas mais recentes.
- O app do Apple Watch funciona em um relógio de verdade, testado em um Apple Watch SE com watchOS 26.

## Desenvolvimento

```sh
swift test          # regras do board, dos filtros, dos MRs, dos links e dos avisos
xcodegen generate   # só depois de criar arquivos ou mudar project.yml
```

| Pasta | Conteúdo |
| --- | --- |
| `Shared` | Modelos, cliente do GitLab, estado e ações |
| `UI` | Telas usadas pelo app e pelos widgets |
| `App`, `Widget`, `Watch` | Pontos de entrada de cada alvo |
| `Tests` | Testes unitários |

## Licença

[MIT](LICENSE). Projeto independente, sem vínculo com a GitLab Inc.
