#
# /etc/bash.bashrc (Harmonia OS — Arch Linux style)
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

shopt -s checkwinsize
shopt -s histappend

export HISTCONTROL=ignoredups:erasedups
export HISTSIZE=1000

if [ -n "$TERM" ] && [ "$TERM" != "dumb" ]; then
	PS1='\[\e[1;36m\][\u@\h \[\e[1;34m\]\W\[\e[1;36m\]]\[\e[0m\]\$ '
else
	PS1='[\u@\h \W]\$ '
fi

alias ls='ls --color=auto'
alias ll='ls -la --color=auto'
alias la='ls -A --color=auto'
alias grep='grep --color=auto'
