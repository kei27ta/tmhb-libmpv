# tmhb-libmpv

Android 版 torne mobile HB のビルドで使う、ARIB 字幕対応の libmpv の JAR を置くリポジトリです。JAR は [Releases](../../releases) にあります。

ARIB caption (libaribcaption) enabled libmpv JARs for Android, used by the build of the torne mobile HB Android app.

## 中身

各 JAR (`default-arm64-v8a.jar`、`default-armeabi-v7a.jar`、`default-x86.jar`、`default-x86_64.jar`) には、その ABI 向けの共有ライブラリが入っています。

| 構成要素 | 版 | 入手元 |
|---|---|---|
| ビルドの土台 | commit `1ecf510` | https://github.com/media-kit/libmpv-android-video-build |
| mpv | v0.39.0 | https://github.com/mpv-player/mpv |
| FFmpeg | n7.1.5 | https://github.com/FFmpeg/FFmpeg |
| libplacebo | v7.349.0 | https://github.com/haasn/libplacebo |
| libaribcaption | commit `d59c9d6403645dd7e8098b02b887a6723b15259b` | https://github.com/xqq/libaribcaption |

そのほかの依存ライブラリ (mbedtls、dav1d、libxml2、libass など) は、上記の土台 (`1ecf510`) の `include/depinfo.sh` に書かれた版を使っています。各 JAR に入っている media_kit の補助ライブラリ (`libmediakitandroidhelper.so`) は、同じ土台の v1.1.7 リリースの JAR から変更せずに取り出したものです。

土台からの変更点は次のとおりです。詳細は `build/build.sh` の冒頭のコメントにあります。

- FFmpeg に libaribcaption を組み込む (`--enable-libaribcaption --enable-decoder=libaribcaption`)
- mpv を 0.39.0 にし、必須の libplacebo を加える
- mpv に `mpv_lavc_set_java_vm()` を加える (土台のパッチと同じ関数。mpv 0.39 ではパッチがそのまま当たらないため追記)

## ライセンス

各構成要素は、それぞれのライセンスに従います。

- mpv: LGPL 2.1 以降 (`-Dgpl=false` でビルド)
- FFmpeg: LGPL 3 以降 (`--enable-version3`、GPL 部分は無効。mbedtls を使うため version 3)
- libplacebo: LGPL 2.1 以降
- libaribcaption: MIT
- そのほかの依存ライブラリ: 各プロジェクトのライセンス

## ソースとビルド手順

ソースは、上の表の各リポジトリから、記載の版 (タグまたはコミット) で入手できます。JAR を作ったスクリプトは `build/` にあります。

WSL2 の Ubuntu 24.04 で、次のように実行します。

```sh
sudo apt install -y build-essential git curl wget unzip zip python3 python3-jinja2 \
  meson ninja-build nasm pkg-config autoconf automake libtool cmake gperf \
  openjdk-17-jdk-headless
bash build/build.sh
```

- 作業ディレクトリは `~/tmhb-libmpv-android` です (`TMHB_WORK` で変更できます)。`/mnt/<ドライブ>` の下は遅く、失敗の原因にもなるので避けてください。
- 成果物は `$TMHB_WORK/artifacts/default-<abi>.jar` です。
- 1 つの ABI だけ試すときは `TMHB_ARCHS=arm64` を付けます。

## リリースの版

| タグ | 内容 |
|---|---|
| `libmpv-android-aribcaption-v1` | 上の表の構成で作った最初の版 |

既存のタグの JAR は差し替えません。作り直した JAR は新しいタグで公開します。
