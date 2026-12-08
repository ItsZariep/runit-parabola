<center>

# Runit on Parabola Linux

Experimental Runit repos stealth from Artix Linux, use with caution

</center>

## Add repository to `/etc/pacman.conf`

```
[runit-parabola]
SigLevel = Required DatabaseOptional
Server = https://zariep.com/runit-parabola/repo
```

> This repo only supports x86_64

## Add keyring

```
curl -LO https://zariep.com/runit-parabola/runit-parabola.gpg
```
```
sudo pacman-key --add runit-parabola.gpg
```
```
sudo pacman-key --lsign-key EC666E5162A692766DE05D5BFEC3748D1F9916CB
```

## Install runit

```
sudo pacman -S openrc-dummy runit
```

> Your openrc packages will now be useless, please replace them with actual -runit packages from `[runit-parabola]` repository

<center>

<div class="gallery">
<a href="img/1.webp" target="_blank">
	<img src="img/1.webp" alt="Screenshot 1">
</a>

<a href="img/2.webp" target="_blank">
	<img src="img/2.webp" alt="Screenshot 2">
</a>
</div>

</center>