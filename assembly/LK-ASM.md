# LogKlerk Assembly CSV Version, v0.0.1

Implementasi `lk` dalam **x86-64 assembly (Linux)**, tanpa libc, murni syscall.
Biner hasil build ±14 KB, tanpa dependensi dinamis.

File: `lk.s` (GNU as, sintaks Intel)

---

## 1. Syarat

| Kebutuhan | Keterangan |
|---|---|
| CPU/OS | x86-64, Linux (bukan macOS/Windows, nomor syscall berbeda) |
| Tool | `as` dan `ld` dari paket **binutils** (hampir pasti sudah ada) |
| Opsional | `gdb`, `strace`, `objdump`, `readelf` |

Cek: `as --version && ld --version`

Install bila belum ada:

```sh
# Debian/Ubuntu     : sudo apt install binutils
# Arch              : sudo pacman -S binutils
# Fedora            : sudo dnf install binutils
# NixOS (sementara) : nix-shell -p binutils
```

> Kenapa GAS, bukan NASM? Supaya tidak perlu install apa pun. Syntax Intel
> dipilih lewat `.intel_syntax noprefix` di baris atas `lk.s`.

---

## 2. Compile

```sh
as --64 -g lk.s -o lk.o                                   # assemble (-g = simbol debug)
ld -z noexecstack -z relro -z now -o lk lk.o              # link
```

Satu baris:

```sh
as --64 -g lk.s -o lk.o && ld -z noexecstack -z relro -z now -o lk lk.o && ls -l lk
```

Arti flag:

| Flag | Fungsi |
|---|---|
| `--64` | paksa mode 64-bit |
| `-g` | simpan info debug (nama baris) untuk gdb |
| `-z noexecstack` | stack **tidak** executable (cegah shellcode di stack) |
| `-z relro -z now` | tabel relokasi dibuat read-only setelah load |

Verifikasi hardening:

```sh
readelf -lW lk | grep GNU_STACK     # harus: RW  (tidak ada 'E')
readelf -lW lk | grep LOAD          # segmen kode (R E) terpisah dari data (RW)
```

### Install

```sh
install -m 0755 lk ~/.local/bin/lk       # pastikan ~/.local/bin ada di $PATH
# atau: sudo install -m 0755 lk /usr/local/bin/lk
```

---

## 3. Konfigurasi

Lokasi: `~/.config/logklerk/lk.conf` (**opsional**; jika tidak ada, default bawaan di dalam biner dipakai).

```ini
[settings]
DIR="$HOME/.local/share/logklerk/"
TZ_OFFSET=25200

[taxonomy]
gg="Googling"
gam="Google AI Mode"
claude="Claude"
soy="Search on Youtube"
diary="Diary"
com="Commentary"
```

Aturan parser:

- `DIR` boleh diawali `$HOME` atau `~`; selain itu dipakai apa adanya (path absolut). Folder dibuat otomatis (`mkdir -p`, mode `0700`).
- `TZ_OFFSET` = selisih detik dari UTC. **WIB = `25200`**, WITA = `28800`, WIT = `32400`. Default `0` (UTC), karena versi tanpa libc tidak membaca database zona waktu.
- Komentar: baris berawalan `#` atau `;`. CRLF dan spasi di sekitar `=` dimaafkan.
- Nama section dan key **case-sensitive**. Maks **32** entri taxonomy; config maks **16 KB** (kelebihannya dipotong).
- `DIR` yang kosong/tidak ada => `$HOME/.local/share/logklerk/`.

---

## 4. Pemakaian

```sh
lk gg what is linux                  # konteks "Googling"
lk gam what is better linux distro   # "Google AI Mode"
lk claude make me nixos config       # "Claude"
lk vi /opt/sh/something.sh           # key tak dikenal => konteks "bash"
lk                                   # mode interaktif
```

Mode interaktif (`exit`, `quit`, atau Ctrl-D untuk keluar):

```
lk> gg what is linux
lk> soy best song 2026
lk> ls -la /etc            <- tercatat sebagai "bash"
lk> lk gg nested           <- perintah lk sendiri pun tercatat ("bash")
```

Tanpa awalan `lk` (sesuai spesifikasi), pasang alias di `~/.bashrc` / `~/.zshrc`:

```sh
for k in gg gam claude soy diary com; do alias "$k=lk $k"; done
```

> Catatan: `claude` di atas akan menimpa perintah `claude` asli di PATH. Hapus dari daftar jika Anda memakai CLI-nya.

### Hasil

Nama file: `YYYYMMDDTHHMMSS.csv` (timestamp entri pertama pada pemanggilan itu), izin `0600`.

```csv
date,context,activity
20261128T154110.755,Googling,what is linux
20261128T154110.756,bash,vi /opt/sh/something.sh
20261128T154110.760,Commentary,"kutip ""ganda"", dan koma"
```

Format ditulis **tanpa spasi setelah koma** (`a,b,c`, bukan `a, b, c`). Ini disengaja: standar CSV (RFC 4180) menganggap spasi itu bagian dari field, dan spasi sebelum tanda kutip merusak quoting. Parser CSV apa pun (Python, LibreOffice, `csvkit`) dapat membacanya tanpa masalah.

Kode exit: `0` sukses, `1` error runtime (pesan di stderr), `2` salah pakai.

---

## 5. Daftar masalah umum assembly dan penanganannya

Setiap baris di tabel ini sudah **diuji** (lihat bagian 6).

### 5.1 Buffer overflow / over-read

| Risiko | Penanganan di `lk.s` |
|---|---|
| Baris input lebih panjang dari buffer | `read_line` menyimpan maks `LINEMAX`=2047 byte, sisanya **dibuang** sampai `\n`. Buffer = `LINEMAX+1` agar selalu ada tempat NUL. |
| Argumen CLI sangat panjang | `bcopy_z` menerima **alamat batas** dan menolak menulis di `>= limit`; hasil dipotong di `ACTMAX`. |
| Ekspansi CSV (tiap `"` menjadi `""`) melebihi buffer | `csv_field` mengecek sisa ruang **sebelum setiap byte**, margin 3 byte (2 output terburuk + kutip penutup). Buffer 8 KB >> kasus terburuk 4 KB. Overflow => entri ditolak, bukan ditimpa. |
| Config raksasa / baris tanpa `\n` | `read()` dibatasi `CONFMAX`; byte terakhir selalu NUL. Parser **tidak menyalin** string (hanya menaruh NUL di tempat dan menyimpan pointer), jadi tak ada copy yang bisa overflow. |
| `HOME`/`DIR` sangat panjang | `build_dir` memakai limit `PATHMAX-32`, menyisakan ruang nama file. Tes: `HOME` 5000 byte => error rapi. |
| Taxonomy > 32 entri | Ada cek `cmp rax, TAX_MAX` sebelum menulis ke tabel pointer. |
| Over-read saat membandingkan string | `starts_with`/`getenv` berhenti di NUL milik **literal**, bukan membaca N byte buta (tidak ada `cmp dword [str], 'abcd'` pada string yang mungkin lebih pendek). |
| `strlen` pada string tak tepercaya | Hanya dipakai untuk argv/env/context dari config (selalu ber-NUL). Data pengguna berbentuk (pointer, panjang). |
| Off-by-one | Setiap buffer `.skip N+1`; tes dengan input tepat di batas dan lebih. |

### 5.2 Register clobbering

| Risiko | Penanganan |
|---|---|
| `syscall` merusak register | Instruksi `syscall` mengubah **`rax`, `rcx`, `r11`** (r8-r10, rdi, rsi, rdx dipertahankan kernel). Tidak ada nilai penting yang disimpan di `rcx`/`r11` melewati syscall. |
| Fungsi merusak register milik pemanggil | Konvensi tunggal (System V): hanya `rbx, rbp, r12-r15` yang dijaga. Fungsi yang memakainya **push di awal & pop di akhir**; kontrak `CLOBBER:` ditulis di komentar tiap fungsi. |
| Nilai penting hilang karena `div` | `div` memakai `rdx:rax`; di `fmt_time` hasil antara disimpan di `r8-r15`/stack, bukan `rdx`. `rdx` selalu di-`xor` sebelum `div`. Divisor 0 tidak mungkin (semua konstanta). |
| Jalur error lupa `pop` | Setiap fungsi punya satu label keluar tempat semua `pop` terjadi; cabang error `jmp` ke sana. |
| Token disisip sementara (mode interaktif) | Byte yang diganti NUL disimpan di `bl` (callee-saved) lalu **dipulihkan** setelah `tax_lookup`. |

### 5.3 Stack

| Risiko | Penanganan |
|---|---|
| Stack overflow lewat rekursi / array lokal | **Tidak ada rekursi** dan tidak ada array di stack. Semua buffer ada di `.bss`. Kedalaman call paling dalam (`_start` -> `interactive` -> `emit_entry` -> `fmt_time` -> `write_dec`) memakai kurang dari 300 byte, konstan. |
| `push`/`pop` tidak seimbang | Dicek lewat pola: tiap fungsi berpasangan `push`..`pop` terbalik; `sub rsp,16` di `fmt_time` dipasangkan `add rsp,16`. |
| Stack executable | `-z noexecstack` + `.note.GNU-stack` => `GNU_STACK RW` (terverifikasi `readelf`). |
| Alignment 16-byte | Tidak ada SSE/`movaps` dan tidak memanggil libc, jadi alignment tidak kritis di sini. Jika Anda menambahkan `call printf`, **wajib** menjaga `rsp % 16 == 0` sebelum `call`. |
| Red zone | Tidak dipakai (tak ada data di bawah `rsp`). |

### 5.4 Syscall dan I/O

| Risiko | Penanganan |
|---|---|
| **Short write** (write menulis sebagian) | `write_all` mengulang sampai semua byte terkirim. |
| `EINTR` (syscall diinterupsi sinyal) | `write`, `read` diulang saat hasil `-4`. |
| `write` mengembalikan 0 => loop tak berujung | `jle` menganggap `<= 0` sebagai error. |
| Hasil syscall tidak dicek | Semua `open`/`write` dicek; error negatif dilaporkan ke stderr dengan exit code 1. |
| Baris log saling menyelip (banyak shell) | 1 entri = **1 `write()`** pada fd `O_APPEND`: posisi tulis ditentukan atomik oleh kernel. |
| Race membuat header ganda | `open(O_CREAT\|O_EXCL)`: hanya pemanggil yang **membuat** file yang menulis header; lainnya `EEXIST` lalu membuka mode append. |
| Direction flag | `cld` di `_start` sebelum `rep movsb`. |
| Kebocoran fd ke proses anak | `O_CLOEXEC` pada semua `open`. |

### 5.5 Keamanan file

| Risiko | Penanganan |
|---|---|
| Log berisi perintah sensitif (token, password di argumen) | File `0600`, folder `0700`. |
| **Symlink attack** (penyerang menaruh `20261128T154110.csv` -> `~/.ssh/authorized_keys`) | `O_NOFOLLOW` + `O_EXCL`. Terbukti: file korban tidak berubah. |
| Injeksi baris CSV (`\n` di argumen memalsukan entri) | `CR`/`LF` diganti spasi; `"` digandakan; field berkoma diberi kutip. |

### 5.6 Aritmatika dan waktu

| Risiko | Penanganan |
|---|---|
| Overflow di `parse_int` | Maksimum 10 digit; hasilnya muat di 64-bit. |
| Waktu negatif akibat `TZ_OFFSET` | Di-clamp ke 0. |
| `clock_gettime` gagal | Fallback ke epoch, tidak crash. |
| Salah hitung tanggal | Algoritma `civil_from_days` (Hinnant) di aritmatika integer; diverifikasi dengan `date -u` dan epoch 0 => 1970-01-01. |
| Digit melebihi lebar | `write_dec` memotong digit tertinggi, tidak menulis keluar field. |

### 5.7 Kesalahan klasik lain (cek saat Anda mengedit)

1. **Lupa NUL terminator** pada string yang dibangun manual.
2. **Operand size ambigu**: GAS Intel mewajibkan `byte ptr` / `dword ptr` / `qword ptr` pada `cmp`/`mov` ke memori dengan imm.
3. **Mencampur `mov eax, ..` dan `mov rax, ..`**: operasi 32-bit meng-nol-kan 32 bit atas, tapi 8/16-bit **tidak** (`mov al, x` menyisakan sampah di `rax`). Gunakan `movzx`.
4. **Tanda (signed/unsigned)**: pakai `jb/ja/jae` untuk pointer dan panjang, `jl/jg` hanya untuk signed. Hasil syscall error = negatif => `js` / `test rax,rax`.
5. **Label lokal GAS** harus diawali `.L` (kalau cuma `.nama`, ia jadi simbol global dan bentrok antar fungsi).
6. **Self-modifying data di `.rodata`**: `default_conf` read-only, karena itu **disalin** ke `confbuf` sebelum diparse in-place.
7. **Memakai `rcx` sebagai penghitung setelah `syscall`** (rusak). Gunakan `r12-r15`.

---

## 6. Cara menguji sendiri

```sh
export HOME=$(mktemp -d)          # sandbox, tidak menyentuh log asli

./lk gg what is linux
./lk com 'koma, "kutip" dan baris'
printf 'gg satu\n  soy dua  \n\nls -la\nexit\n' | ./lk

# validasi CSV sungguhan
python3 - <<'PY'
import csv, glob, os
for f in glob.glob(os.environ["HOME"] + "/.local/share/logklerk/*.csv"):
    assert all(len(r) == 3 for r in csv.reader(open(f))), f
print("OK")
PY

# input ekstrem (tidak boleh crash)
./lk gg "$(head -c 100000 /dev/zero | tr '\0' A)"; echo rc=$?
head -c 1000000 /dev/zero | tr '\0' B | ./lk;       echo rc=$?

# HOME tak ada / folder tak bisa ditulis
env -u HOME ./lk gg x;  echo rc=$?
```

Debug:

```sh
gdb ./lk                         # lalu: b _start / b emit_entry / run gg tes / layout asm
strace -f ./lk gg tes            # lihat tiap syscall & nilai kembaliannya
objdump -d -M intel lk | less    # bongkar hasil
```

Dengan `-g`, `gdb` menampilkan baris `.s`. Gunakan `info registers` dan `x/s $rsi` untuk memeriksa clobbering.

---

## 7. Batasan yang diketahui (v0.0.1)

- **Satu file per pemanggilan** sesuai spesifikasi nama `YYYYMMDDTHHMMSS.csv`. Pemakaian CLI harian akan menghasilkan banyak file kecil. Opsi untuk v0.0.2: rotasi per-hari (`YYYYMMDD.csv`) atau per-sesi shell.
- **Mode interaktif hanya mencatat**, tidak mengeksekusi perintah. Eksekusi (`execve`/`fork`) akan menambah permukaan serangan; sebaiknya dikerjakan setelah versi ini stabil.
- **CSV formula injection**: bila CSV dibuka di Excel/LibreOffice, field berawalan `=`, `+`, `-`, `@` bisa dievaluasi sebagai rumus. Log pribadi aman; jika dibagikan, tambahkan awalan `'` saat ekspor.
- Waktu = UTC + `TZ_OFFSET` manual (tanpa DST/tzdata).
- Hanya x86-64 Linux. Untuk ARM64 (Raspberry Pi, Apple Silicon di Linux) nomor syscall dan instruksi harus ditulis ulang.
- Tidak ada `fsync`: jika listrik padam mendadak, entri terakhir bisa hilang di cache OS.
- `XDG_CONFIG_HOME` belum dibaca; lokasi config tetap `~/.config/logklerk/lk.conf`.
