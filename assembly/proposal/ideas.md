# LogKlerk Assembly CSV Version, v0.0.1
---
##  Configuration
example on .config/logklerk/lk.conf
[settings]
DIR="$/(your default recommendation to avoid any problems)/YYYYMMDDTHHMMss.csv"
[taxonomy]
gg="Googling"
gam="Google AI Mode"
claude="Claude"
soy="Search on Youtube"
diary="Diary"
com="Commentary"

---
## Terminal Input
lk (to enter the lk interactive mode that can log anything being typed including lk command itself, linux command, and non linux command like alias)
### example inside lk mode:
gg what is linux
gam what is better linux distro
claude make me nixos custom configurtion.nix
### example without the lk mode
lk gg what is linux
lk gam what is better linux distro
claude make me nixos custom configuration.nix
## inside the file contain Result, file name YYYYMMDDTHHmmss.csv
date, context, activity
YYYYMMDDTHHmmss.SSS, Googling, what is linux
YYYYMMDDTHHmmss.SSS, Google AI Mode, what is linux
YYYYMMDDTHHmmss.SSS, Claude AI, make it better at this
YYYYMMDDTHHmmss.SSS, bash, vi /opt/sh/something.sh
YYYYMMDDTHHmmss.SSS, Search on Youtube, best song 2026
YYYYMMDDTHHmmss.SSS, Commentary, who do x is (explanation)
YYYYMMDDTHHmmss.SSS, Google AI Mode, coba generate gambar ss LogKlerk baru, warna teks format, dst sama, tetapi yang beda adalah background, terminal, intinya ini adalah ricing personal saya, sementara saya ingin dokumentasi LogKlerk namun di PC desktop orang lain WM orang lain ricingan orang lain yang lebih general, jadi buatkan versi tersebut isinya wajib sama
YYYYMMDDTHHmmss.SSS, Gemini AI Free, coba generate gambar ss LogKlerk baru, warna teks format, dst sama, tetapi yang beda adalah background, terminal, intinya ini adalah ricing personal saya, sementara saya ingin dokumentasi LogKlerk namun di PC desktop orang lain WM orang lain ricingan orang lain yang lebih general, jadi buatkan versi tersebut isinya wajib sama
