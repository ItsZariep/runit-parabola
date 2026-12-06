# Runit on Parabola Linux

Experimental Runit repos stealth from Artix Linux, use with caution

## Add repository to `/etc/pacman.conf`

```
[runit-parabola]
SigLevel = Required DatabaseOptional
Server = https://itszariep/github.io/runit-parabola/repo
```

> This repo only supports x86_64


## Add keyring

```
curl -LO https://itszariep.github.io/runit-parabola/runit-parabola.gpg
```
```
sudo pacman-key --add runit-parabola.gpg
```
```
sudo pacman-key --lsign-key EC666E5162A692766DE05D5BFEC3748D1F9916CB
```