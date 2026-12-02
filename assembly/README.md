# LogKlerk asm v0.1.0

Build: `make` (butuh `as` + `ld` dari binutils) → binary `./lk`.

## Struktur
```
src/main.asm              urutan include saja
src/config/               jarang diubah (tampilan, default, konstanta)
  consts.inc              syscall, flag, ukuran buffer, layout record
  defaults.inc            isi lk.conf default, nama env/config, key setting
  settings_tab.inc        peta key lk.conf -> variabel
  theme.inc               nama warna, kode ANSI, warna default per kolom
  ui.inc                  banner, prompt, prefix, teks help, pesan error
src/core/                 logika
  util codec timefmt output session config tail exec lkset repl .asm
  format.inc strings.inc state.inc macros.inc
src/modules/              lkloader (core), lkc (baca), lks (cari)
src/assets/banner.txt     ASCII art banner
scripts/genmods.sh        membuat src/modules.inc otomatis
```

## Nama file log (per sesi)
`<LK_DIR>/YYYYMMDDhhmmss.<ext>` — satu file per sesi (satu kali jalan `lk`).
File dibuat dengan `O_EXCL`; bila nama sudah ada (dua sesi di detik yang sama) dicoba
`..._1`, `..._2`, … sehingga log lama tidak pernah tertimpa/ditambah sesi lain.

lk.conf:
```
LK_NAME_FORMAT="YYYYMMDDhhmmss"
LK_DEFAULT_EXTENSION="logk"     # logk | csv | md  (selain itu -> logk)
```
`lkc` / `lks` membaca semua `.logk .csv .md .bin` di `LK_DIR`.
