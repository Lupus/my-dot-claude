#!/bin/bash



# Your existing prompt part

debian_chroot=""

[ -r /etc/debian_chroot ] && debian_chroot="$(cat /etc/debian_chroot)"

prompt="${debian_chroot:+($debian_chroot)}\033[01;32m$(whoami)@$(hostname -s)\033[00m:\033[01;34m$(pwd)\033[00m"



# ccusage part (pass stdin to it)

ccusage_output=$(npx -y ccusage@latest statusline 2>/dev/null)



# Combine with separator

printf "%b | %s" "$prompt" "$ccusage_output"
