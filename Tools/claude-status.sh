#!/bin/sh
# Optional Claude Code status line. Save allowance numbers only.
set -eu
umask 077
dir="$HOME/.config/ipad-control-center"
mkdir -p "$dir"
tmp=$(mktemp "$dir/status.XXXXXX")
trap 'rm -f "$tmp"' EXIT
/usr/bin/perl -MJSON::PP -0777 -ne '
    my $limits = decode_json($_)->{rate_limits} // {};
    my %out;
    for my $key ("five_hour", "seven_day") {
      my $window = $limits->{$key} or next;
      next unless defined $window->{used_percentage};
      $out{$key} = { used => 0+$window->{used_percentage}, reset => 0+$window->{resets_at} };
    }
    print encode_json(\%out) if %out;
' > "$tmp"
if [ -s "$tmp" ]; then mv "$tmp" "$dir/claude.json"; fi
printf 'Claude Code'
