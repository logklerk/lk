#!/usr/bin/env python3
# Authors sd/rev1.tsv (id<TAB>kind<TAB>text). PUBLIC TEXT ONLY: common shell
# commands/flags/words typed from general knowledge; never derived from any
# user's logs. Ranking is by judgement (hot list first), not a measured corpus.
US = "\x1f"
hot = [  # ids 16..127  (exactly 112)
 "ls","cd ","git ","status","git status","commit ","-m ","push","pull","sudo ",
 "apt ","install ","nix ","docker ","ssh ","cat ","grep ","echo ","systemctl ","--help",
 "lk","lkc","lkc ","lks ","lkso ","nixos-rebuild ","switch ","--option ","extra-substituters ","https://",
 "http://","/etc/","/usr/","/home/","/var/","/tmp/","~/",".config/","~/.config/",".local/share/",
 "cp ","mv ","rm ","-rf ","mkdir ","-p ","chmod ","chown ","find ","-name ",
 "python3 ","python ","pip ","cargo ","build","run ","test","make ","npm ","node ",
 "curl ","wget ","tar ","-xzf ","-czf ","vim ","nano ","less ","head ","tail ",
 "-f ","-n ","-v ","-r ","-l ","-a ","-la","-h ","--version","--verbose ",
 "add ","checkout ","branch","merge ","log","diff","clone ","remote ","origin ","main",
 "update","upgrade","remove ","search ","list","start","stop","restart","enable ","disable ",
 "the ","and ","to ","of ","a ","in ","is ","for ","with ","on ",
 "that ","this ",
]
assert len(hot)==112 and len(set(hot))==112, (len(hot),len(set(hot)))
more = """
git add |git commit -m |git push origin |git pull origin |git checkout -b |git diff |git log |git clone |git stash|git rebase |git merge |git branch|git fetch|git reset |git remote -v|git init|git tag |git show |git restore |git rm |git mv |git config |git blame |git cherry-pick |
ls -la|ls -l|ls -a|ll|la|pwd|clear|exit|history|whoami|date|uptime|top|htop|df -h|du -sh |free -h|ps aux|kill |killall |which |whereis |man |info |type |alias |source |export |env|printenv|set |unset |
sudo apt |sudo apt-get |sudo systemctl |sudo nixos-rebuild |sudo pacman -S |sudo dnf |sudo rm |sudo mv |sudo cp |sudo vim |sudo nano |sudo chmod |sudo chown |sudo -i|sudo su|sudo reboot|sudo shutdown |apt-get |apt update|apt upgrade|apt install |apt remove |apt search |apt list |dpkg -i |dpkg -l|snap |flatpak |pacman -Syu|pacman -S |yay -S |dnf install |yum install |brew install |brew update|
systemctl status |systemctl start |systemctl stop |systemctl restart |systemctl enable |systemctl disable |systemctl --user |journalctl -u |journalctl -xe|journalctl -f|--now |--user |-u |
nix-shell |nix-env |nix-build |nix-collect-garbage|nix develop|nix build|nix run |nix flake |nix-channel |home-manager switch|flake.nix|configuration.nix|--flake |--impure|--show-trace|--upgrade|nixpkgs|nixos|-p |-A |-i |
docker run |docker ps|docker ps -a|docker build |docker images|docker exec -it |docker stop |docker rm |docker rmi |docker pull |docker compose |docker-compose |docker logs |docker volume |docker network |-it |--rm |-d |-v |-e |--name |-p 80:80 |Dockerfile|docker-compose.yml|
ssh-keygen |ssh-copy-id |scp |rsync -av |rsync |sftp |ping |traceroute |nslookup |dig |netstat |ss -tulpn|ip addr|ip a|ifconfig|nmap |iptables |ufw |curl -s |curl -L |curl -o |curl -X POST |wget -O |-H |-d |-X |--data |-sS |-fsSL |localhost|127.0.0.1|0.0.0.0|:8080|:3000|:80|:443|
cat /etc/|cat ~/|tail -f |tail -n |head -n |less +F |grep -r |grep -i |grep -v |grep -n |grep -E |egrep |sed -i |sed -e |sed 's/|awk '|awk -F |sort |sort -u|sort -n |uniq |uniq -c|wc -l|cut -d |cut -f |tr -d |xargs |xargs -I |tee |tee -a |basename |dirname |readlink -f |realpath |touch |stat |file |ln -s |diff -u |patch |
find . -name |find / -name |find . -type f |-type f |-type d |-exec |-maxdepth |-mtime |-size |locate |updatedb|
tar -xzf |tar -czf |tar -xf |tar -cf |tar xvf |tar xzf |tar czf |gzip |gunzip |zip |unzip |7z |xz |bzip2 |zcat |
chmod +x |chmod 755 |chmod 644 |chmod -R |chown -R |chgrp |umask |setfacl |getfacl |
python3 -m |python3 -m venv |python -m venv |source venv/bin/activate|source .venv/bin/activate|pip install |pip3 install |pip install -r requirements.txt|pip list|pip freeze|pytest|python3 -m pytest|requirements.txt|main.py|.py|import |def |class |print(|__name__|
cargo build|cargo run|cargo test|cargo check|cargo build --release|cargo fmt|cargo clippy|cargo add |cargo new |cargo install |cargo update|rustc |rustup |Cargo.toml|Cargo.lock|src/main.rs|src/lib.rs|.rs|
npm install|npm run |npm run dev|npm run build|npm start|npm test|npx |yarn |yarn add |pnpm |node_modules|package.json|package-lock.json|.js|.ts|.json|.yaml|.yml|.toml|.md|.txt|.log|.conf|.sh|.html|.css|
make clean|make install|make test|make -j|cmake |cmake --build |gcc |g++ |clang |-o |-O2 |-Wall |-std=|ld |as |objdump -d |gdb |valgrind |strace |ltrace |readelf |nm |
vim |vi |nvim |emacs |nano |code |code .|vim ~/|nvim ~/|$EDITOR |:wq|:q!|
echo "|echo $|echo $HOME|echo $PATH|$HOME/|$PATH|$USER|$PWD|$(|${|&& |\\| |>> |> /dev/null|2>&1|2>/dev/null|/dev/null|/dev/|/proc/|/sys/|/bin/|/sbin/|/opt/|/mnt/|/media/|/run/|/srv/|/root/|/lib/|/boot/|/nix/store/|/usr/bin/|/usr/local/|/usr/share/|/var/log/|/etc/nixos/|/etc/ssh/|/etc/hosts|/etc/passwd|/etc/fstab|~/Downloads/|~/Documents/|~/.ssh/|~/.local/|~/.bashrc|~/.zshrc|~/.profile|~/.config/|.ssh/|.git/|.gitignore|.env|.bashrc|.zshrc|.profile|
mount |umount |lsblk|blkid|fdisk -l|mkfs.|dd if=|parted |lsusb|lspci|lsmod|modprobe |dmesg|uname -a|uname -r|lscpu|hostname|hostnamectl|timedatectl|loginctl|nmcli |bluetoothctl|pactl |amixer |xrandr|xdg-open |notify-send |wl-copy|wl-paste|xclip |
crontab -e|crontab -l|at |sleep |watch |time |nohup |bg|fg|jobs|disown|screen |tmux |tmux attach|tmux new -s |tmux ls|
gpg |openssl |sha256sum |md5sum |base64 |jq |yq |xxd |hexdump -C |od -c |strings |bc|expr |seq |shuf |rev |paste |column -t|
lkset|lkset tail |lkloader|taxonomy|commands|lktags|lkc -md|lkc -csv|lkc -tsv|lks -md|lksn |
the|and|that|have|for|not|with|you|this|but|his|from|they|say|her|she|will|one|all|would|there|their|what|out|about|who|get|which|when|make|can|like|time|just|him|know|take|people|into|year|your|good|some|could|them|see|other|than|then|now|look|only|come|its|over|think|also|back|after|use|two|how|our|work|first|well|way|even|new|want|because|any|these|give|day|most|us|
 of the | in the | to the | and the | on the | for the | it is | is a | there is | want to | going to | need to | have to | have a | will be | can be | check | fix | bug | error | issue | issues | notes | note | todo | meeting | call | email | read | write | writing | review | reviewing | planning | plan | research | learn | learning | study | studying | project | task | tasks | work | working | testing | deploy | deploying | config | configuration | setup | setting up | install | update | backup | restore | debug | debugging | refactor | refactoring | feature | release | merge | commit | draft | final | idea | ideas | thinking | reading | watching | video | videos | music | lunch | dinner | breakfast | coffee | walk | gym | sleep | shopping | cleaning | cooking | 
Googling|Google AI Mode|Claude|Search on Youtube|Diary|Commentary|
""".replace("\n","")
extra=[]
for part in more.split("|"):
    if part=="" : continue
    extra.append(part)
seen=set(hot)
rows=[]
for i,t in enumerate(hot): rows.append((16+i,"TEXT",t))
nid=128
for t in extra:
    if t in seen or len(t)<2: continue
    seen.add(t); rows.append((nid,"TEXT",t)); nid+=1
ctx=[(0,"CTX","none"+US),(1,"CTX","bash"+US),(2,"CTX","lk"+US+"commands"),(3,"CTX","lk"+US+"lktags")]
rows=ctx+rows
with open("src/sd/rev1.tsv","w",encoding="latin-1",newline="") as f:
    for i,k,t in rows: f.write(f"{i}\t{k}\t{t}\n")
print(len(rows),"rows; max id",rows[-1][0])
