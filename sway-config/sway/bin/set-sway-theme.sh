#!/bin/bash
if [ "$XDG_CURRENT_DESKTOP" = "sway" ]; then
    gsettings set org.gnome.desktop.interface gtk-theme 'Nordic' || true
    gsettings set org.gnome.desktop.interface icon-theme 'Nordzy' || true
    gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' || true
    gsettings set org.gnome.desktop.interface gtk-application-prefer-dark-theme true || true
fi
