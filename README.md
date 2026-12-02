<p align="center"><img src="docs/icon.png" width="128" alt="Ícone do Áudio para MP3"></p>

# Áudio para MP3

App nativo de macOS (Swift + SwiftUI) que converte áudio para MP3 **inteiramente no seu Mac**:
sem servidor, sem upload, sem internet. Os arquivos nunca saem da sua máquina.

É a versão nativa do conversor web que vivia num `index.html` (ainda disponível em [`web/`](web/index.html)).

![Janela do app com arquivos convertidos](docs/screenshot.png)

## Baixar

**[⬇ Baixe a versão mais recente](https://github.com/lucasAlmeidaSilveira/wav-to-mp3/releases/latest)**
(`Audio-para-MP3-x.y.z.dmg`). Funciona em Macs com Apple Silicon e Intel, macOS 14 ou mais novo
(testado no macOS 26).

1. Abra o `.dmg` e arraste o **Áudio para MP3** para a pasta **Aplicativos**.
2. Na primeira vez, o macOS avisa que não pôde verificar o app. O app não passa pela
   notarização da Apple (isso exige uma conta paga de desenvolvedor); o código está todo aqui
   e você pode compilá-lo você mesmo (veja abaixo). Para liberar:
   - **macOS 15 ou mais novo:** tente abrir o app, feche o aviso, vá em
     **Ajustes do Sistema › Privacidade e Segurança**, role até o fim e clique em
     **Abrir Mesmo Assim** ao lado do aviso sobre o Áudio para MP3. Confirme com a senha.
   - **macOS 14:** clique no app com o botão direito, escolha **Abrir** e confirme.
   - Ou, pelo Terminal: `xattr -dr com.apple.quarantine "/Applications/Áudio para MP3.app"`

Só é preciso fazer isso uma vez.

## Compilar e instalar pelo código

Requisitos: macOS 14 ou mais novo e as ferramentas de linha de comando da Apple
(`xcode-select --install`) ou o Xcode, com Swift 6.

```sh
./scripts/install.sh            # compila em release e instala em /Applications
./scripts/install.sh ~/Applications   # ou em outra pasta
```

Só montar o `.app` sem instalar: `./scripts/build-app.sh` (sai em `build/Áudio para MP3.app`;
com `--universal`, Apple Silicon + Intel). Os arquivos de uma versão nova (DMG, ZIP e SHA-256
em `dist/`) saem de `./scripts/release.sh`.

## Como usar

1. Arraste arquivos ou **pastas** de áudio para a janela, solte no ícone do Dock, use
   **Abrir com › Áudio para MP3** no Finder ou clique em **+** (⌘O).
2. Escolha a qualidade (bitrate) no topo.
3. Clique em **Converter tudo** (⌘↩).
4. Os MP3 vão para a pasta escolhida em **Salvar em** (por padrão, a mesma pasta do original).
   Clique na lupa (ou dê dois cliques na linha) para mostrar o arquivo no Finder.

O app nunca sobrescreve nada: se `musica.mp3` já existe, salva `musica 2.mp3`. O MP3 é gravado
num arquivo temporário oculto e só aparece quando está completo. Se a pasta do original não
aceitar escrita, o MP3 vai para Downloads (e a linha avisa).

## Formatos de entrada

| Formato | Extensões | Observação |
|---|---|---|
| WAV | `.wav` | PCM inteiro ou float, e os demais tipos que o Core Audio lê |
| MP3 | `.mp3` | útil para mudar o bitrate |
| M4A / AAC / ALAC | `.m4a`, `.aac`, `.mp4` | |
| OGG (Vorbis, FLAC) | `.ogg`, `.oga` | lido pelo Core Audio (testado no macOS 26) |
| OPUS | `.opus` | áudios do **WhatsApp**; tem leitor próprio se o macOS não abrir Ogg |
| FLAC | `.flac` | |
| WebM | `.webm`, `.weba` | gravações de navegador (Opus); leitor próprio, o Core Audio não abre WebM |
| AIFF | `.aif`, `.aiff`, `.aifc` | |
| CAF, AMR, AC-3, AU | `.caf`, `.amr`, `.ac3`, `.au` | |

WMA não é suportado (o macOS não tem decoder). Quando um arquivo não pode ser lido, a linha
mostra o motivo.

## O que faz

- Conversão em **lote**, com até 4 arquivos em paralelo (formatos misturados)
- Bitrate selecionável: 96 / 128 / 192 / 256 / 320 kbps (CBR, joint stereo)
- **Preserva a taxa de amostragem** original quando o MP3 aceita (8 a 48 kHz); acima disso
  (88,2/96 kHz…), reamostra para 44,1 kHz
- Mono e estéreo (arquivos com mais canais usam os dois primeiros)
- Grava o quadro LAME/Xing: os players mostram a duração exata
- Progresso por arquivo, botão **Parar**, contador no ícone do Dock
- Rápido: ~70× o tempo real por arquivo num Mac com Apple Silicon (8 min de WAV em ~6,5 s)
- Lê o arquivo em blocos: não carrega horas de áudio na memória

## Como funciona

A leitura usa o **Core Audio** (`AVAudioFile`), que decodifica quase tudo na taxa original.
Antes, o app identifica o formato pelos bytes do cabeçalho; quando o Core Audio não dá conta,
entram os leitores próprios (o equivalente nativo do "plano B" da versão web):

- **WebM**: um leitor EBML mínimo separa os pacotes Opus (inclusive com tamanho "desconhecido",
  como o `MediaRecorder` grava), que são decodificados pelo decoder Opus do Core Audio;
- **OPUS em Ogg**: o contêiner é separado em Swift e os pacotes vão para o mesmo decoder,
  descartando o *pre-skip* e o enchimento final (granule position).

A codificação MP3 usa o **[LAME](https://lame.sourceforge.io) 4.0** (`libmp3lame`, em C), o
mesmo encoder que a versão web usava portado para JavaScript (lamejs). O código-fonte do LAME
vem junto em `Sources/CLame`, só o encoder, compilado pelo próprio Swift Package Manager.

```
wav-to-mp3/
├── Package.swift
├── Sources/
│   ├── CLame/                ← libmp3lame (LAME 4.0, LGPL) + config.h escrito à mão
│   ├── AudioConverterCore/   ← leitura (Core Audio, WebM, Ogg/Opus) e codificação MP3
│   └── AudioParaMP3/         ← o app SwiftUI
├── Tests/AudioConverterCoreTests/
├── Resources/                ← Info.plist e ícone
├── scripts/                  ← build, instalação, release, testes, ícone
└── web/index.html            ← a versão web original
```

## Testes

```sh
./scripts/test.sh
```

Os testes geram áudio na hora (WAV sintético convertido pelo `afconvert` para AIFF, FLAC, M4A e
CAF) e usam duas gravações reais em `Fixtures/` (WebM do Chrome e um `.opus` no formato do
WhatsApp). Conferem taxa, canais e duração do MP3, o corte do *pre-skip*, o alinhamento
amostra a amostra do decoder Opus próprio contra o do Core Audio, as mensagens de erro e o
cancelamento sem deixar arquivo pela metade.

O `test.sh` existe porque, só com as Command Line Tools (sem Xcode), o `swift test` não acha
o framework Testing sozinho.

## Observações

- Formatos já comprimidos (OPUS, AAC, OGG) costumam ficar **maiores** em MP3, porque o MP3 é
  menos eficiente. Para áudios de voz do WhatsApp, 96 ou 128 kbps já bastam.
- Abaixo de 32 kHz o MP3 usa MPEG-2/2.5, que vai até 160 kbps: um bitrate maior é ajustado
  automaticamente.

## Licença do LAME

O LAME é distribuído sob a [LGPL](Sources/CLame/COPYING). Este app o compila a partir do
código-fonte incluído no repositório, sem modificações (só o `config.h` é próprio, no lugar do
`./configure`). O app distribuído leva a licença do LAME em `Contents/Resources`, e todo o
código para recompilá-lo (inclusive com outra versão do LAME) está neste repositório.
