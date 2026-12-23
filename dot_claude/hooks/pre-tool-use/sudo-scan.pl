#!/usr/bin/perl
# Is sudo run by this shell command, or only mentioned in its text?
# Command on stdin. Exit 0 = only mentioned (or absent); anything else = run, or
# not certain. block-dangerous-commands.sh asks on every non-zero exit, a crash included.
# Table test: bin/tests/block-dangerous-commands.test.sh
use strict;
use warnings;
no warnings 'recursion';

my $WORD = qr/(?:(?<![\w-])|\\[nt])sudo(?![\w-])/;
# Inside code of another language: old hook's rule plus quotes, so s/sudo/x/ stays quiet.
my $CODE = qr/(?:^|[\s;&|(\['"\x60,])sudo(?:[\s'"\x60,]|$)/;

sub set { return map { $_ => 1 } @_ }
my %RESERVED = set(qw(if then elif else fi do done while until esac ! { } coproc));
# Print or look up their arguments, never run them.
my %DATA = set(qw(echo print printf rg grep egrep fgrep which type whence where whereis man ls stat file cat test [ [[ : true));
my %WRAP = set(qw(env command builtin exec nohup time xargs timeout gtimeout nice ionice stdbuf setsid caffeinate noglob nocorrect));
my %SHELL = set(qw(bash sh zsh dash ksh fish csh tcsh nu));
my %EVAL = set(qw(eval trap watch));
my %STDIN = set(qw(at batch crontab parallel)); # run what they read
my $LANG = qr/^(?:python[\d.]*|perl|ruby|node|bun|deno|osascript|php|lua|g?awk|mawk)$/;
my $PANE = qr/^(?:tuios|tuios-step|tmux)$/;
# Subcommands whose text lands at a shell prompt or is run in a pane.
my $TYPED = qr/^(?:send(?:-text|-keys)?|(?:new|split)-window|popup|run(?:-command)?|call|tape|xpanes|tmux|tmux-shim|(?:set|paste)-buffer)$/;
my $CODE_OPT = qr/^(?:-\w*c|-x|--(?:commands?|cmd|exec|run|eval|rsync-path))$/;

my %written; # basenames of files this command writes: running one runs unseen text
my $steps = 0;

sub ask { exit 1 }

sub is_exec {
  my $n = shift;
  return $WRAP{$n} || $SHELL{$n} || $EVAL{$n} || $n eq 'ssh' || $n =~ $LANG || $n =~ $PANE;
}

# ── Words: v = value after quote removal, k = v with "$" only where the shell
# expands, q = starts quoted, e = has quotes, b = has a backslash, p = <(…)
sub base { my $s = shift; $s =~ s/^[=^]//; $s =~ s{.*/}{}s; return $s }

sub command {
  my @w = @_;
  ask() if ++$steps > 5000;
  shift @w while @w && !$w[0]{q} && ($RESERVED{ $w[0]{v} } || $w[0]{v} =~ /^\w+(?:\[[^\]]*\])?\+?=/);
  return unless @w;
  my ($c, @a) = @w;
  my $n = base($c->{v});
  ask() if $n eq 'sudo' || $written{$n} || base($c->{k}) =~ /\$|\{\}/; # unknown command
  return if $DATA{$n};

  if ($WRAP{$n}) {
    ask() if $n eq 'env' && grep { $_->{v} =~ /^-\w*S|^--split/ } @a;
    ask() if $n eq 'xargs' && grep { !$_->{e} && is_exec(base($_->{v})) && !$WRAP{ base($_->{v}) } } @a;
    for my $i (0 .. $#a) {
      next if $a[$i]{v} =~ /^-|^\w+=|^[\d.]+[smhd]?$/;
      command(@a[ $i .. $#a ]);
      # After an option this may have been its value: the next word is a candidate too.
      last unless $i && $a[ $i - 1 ]{v} =~ /^-/ && $a[ $i - 1 ]{v} !~ /^-(?:[0rtpi]+|\w*\d+|-[\w-]+=.*)$/s;
    }
    return;
  }

  if ($SHELL{$n}) {
    my ($code, $script, $skip);
    for my $x (@a) {
      if ($skip) { $skip = 0; next }
      if ($x->{v} =~ /^--commands?=(.*)/s) { scan($1); $code = $script = $x; last }
      if ($x->{v} =~ /^(?:-\w*c\w*|--commands?)$/) { $code = 1; next }
      if ($x->{v} =~ /^(?:[-+]\w*[oO]|--rcfile|--init-file)$/) { $skip = 1; next }
      next if $x->{v} =~ /^[-+]./;
      $script = $x;
      last;
    }
    ask() unless $script; # reads its code from stdin
    if (!$code) { ask() if $script->{p} || $script->{v} =~ m{^-$|^/dev/} || $written{ base($script->{v}) } }
    elsif (!ref $code) { scan($script->{v}) }
  }
  elsif ($n eq '.' || $n eq 'source') {
    ask() if !@a || $a[0]{p} || $a[0]{v} =~ m{^-$|^/dev/} || $written{ base($a[0]{v}) };
  }
  elsif ($EVAL{$n}) { scan(join ' ', map { $_->{v} } @a) }
  elsif ($STDIN{$n}) { ask() }
  elsif ($n eq 'ssh') {
    while (@a && $a[0]{v} =~ /^-/) {
      my $o = shift @a;
      my $val = $o->{v} =~ /^-\w*[BbcDEeFIiJLlmOoPpQRSWw]$/ && @a ? shift(@a)->{v} : '';
      ask() if "$o->{v} $val" =~ $WORD;
    }
    shift @a; # host
    ask() unless @a; # remote shell reads stdin
    return scan(join ' ', map { $_->{v} } @a);
  }
  elsif ($n =~ $LANG) {
    my ($file) = grep { $_->{v} !~ /^-./ } @a;
    if ($n =~ /awk$/ || grep { $_->{v} =~ /^-\w*[ceEpn]|^--(?:eval|print)/ } @a) {
      ask() if grep { $_->{v} =~ $CODE } @a;
    }
    else { ask() if !$file || $file->{p} || $file->{v} eq '-' || $written{ base($file->{v}) } }
  }
  elsif ($n =~ $PANE && grep { $_->{v} =~ $TYPED } @a) {
    ask() if grep { $_->{v} =~ $WORD || $_->{k} =~ /\$/ || $_->{v} =~ /^-$|-buffer$/ } @a;
  }
  elsif ($n eq 'tee') { $written{ base($_->{v}) } = 1 for @a }

  # Any other command may run its arguments (find -exec, docker exec, a wrapper we don't know).
  for my $i (0 .. $#a) {
    my ($x, $prev) = ($a[$i], $i ? $a[ $i - 1 ]{v} : '');
    my $m = base($x->{v});
    ask() if $m eq 'sudo' && (!$x->{e} || $prev =~ /^(?:--|-(?:exec|ok)(?:dir)?)$/);
    scan($x->{v}) if $prev =~ $CODE_OPT;
    scan($2) if $x->{v} =~ /^(--[\w-]+)=(.*)/s && $1 =~ $CODE_OPT;
    if (!$x->{e} && is_exec($m)) { command(@a[ $i .. $#a ]); last }
  }
}

# ── Parser: pos($$t) is the cursor; every expansion is scanned where it stands
sub scan {
  my $text = shift;
  ask() if ++$steps > 5000;
  pos($text) = 0;
  list(\$text, '');
}

# $(…), backticks, ${…}, $x: true when one was consumed.
sub expansion {
  my ($t, $add, $dq) = @_;
  my $from = pos $$t;
  if ($$t =~ /\G\$\(/gc) { list($t, ')') }
  elsif ($$t =~ /\G\x60((?:[^\x60\\]++|\\.)*+)\x60/gcs) {
    my $in = $1;
    $in =~ s/\\([\x60\\\$])/$1/g;
    $in =~ s/\\"/"/g if $dq;
    scan($in);
  }
  elsif ($$t =~ /\G\x60/gc) { ask() }
  elsif ($$t =~ /\G\$\{/gc) {
    until ($$t =~ /\G\}/gc) {
      next if $$t =~ /\G\\./gcs || $$t =~ /\G[^\\'"\x60\$}]+/gc;
      next if $dq ? $$t =~ /\G'/gc : $$t =~ /\G'[^']*'/gc;
      if ($$t =~ /\G"/gc) { quoted($t, '"', sub { }); next }
      expansion($t, sub { }, $dq) or ask();
    }
  }
  elsif ($$t =~ /\G\$/gc) { }
  else { return 0 }
  $add->(substr($$t, $from, pos($$t) - $from), '$');
  return 1;
}

# Double-quoted text up to $end, or a heredoc body ($end = '').
sub quoted {
  my ($t, $end, $add) = @_;
  while (1) {
    if ($$t =~ /\G\z/gc) { $end eq '' ? return : ask() }
    return if $end ne '' && $$t =~ /\G"/gc;
    next if $$t =~ /\G\\\n/gc;
    if ($$t =~ /\G\\([\$\x60"\\])/gc || $$t =~ /\G(\\|"|[^\\"\x60\$]+)/gc) { $add->($1); next }
    expansion($t, $add, 1) or ask();
  }
}

# Commands up to the end of the text, or to the ")" that closes a $(…).
sub list {
  my ($t, $close) = @_;
  my ($w, $redir, @cmd, @docs);
  my ($paren, $case) = (0, 0);
  my $touch = sub { $w ||= { v => '', k => '', q => 0, e => 0, b => 0, p => 0 } };
  my $add = sub {
    my ($v, $k) = @_;
    if (!defined $k) { ($k = $v) =~ tr/$/_/ }
    $touch->();
    $w->{v} .= $v;
    $w->{k} .= $k;
  };
  my $quote = sub { $w or $touch->()->{q} = 1; $w->{e} = 1 };
  my $flush = sub {
    return unless $w;
    my $x = $w;
    undef $w;
    if ($redir) {
      if ($redir =~ /^<<-?$/) { push @docs, [ $x, $redir ] }
      elsif ($redir =~ />/) { $written{ base($x->{v}) } = 1 }
      $redir = '';
      return;
    }
    if (!$x->{q} && !grep { !$RESERVED{ $_->{v} } } @cmd) {
      $case++ if $x->{v} eq 'case';
      $case-- if $x->{v} eq 'esac';
    }
    push @cmd, $x;
  };
  my $end = sub {
    $flush->();
    ask() if $redir;
    my @c = @cmd;
    @cmd = ();
    command(@c);
  };

  while (1) {
    if ($$t =~ /\G\z/gc) {
      $end->();
      ask() if $close || $paren || @docs || $case > 0;
      return;
    }
    next if $$t =~ /\G\\\n/gc;
    if ($$t =~ /\G\\(.)/gcs) { $add->($1); $w->{b} = 1; next }
    if ($$t =~ /\G'([^']*)'/gc) { $quote->(); $add->($1); next }
    if ($$t =~ /\G\$'((?:[^'\\]++|\\.)*+)'/gcs) {
      my $s = $1;
      my %c = (n => "\n", t => "\t");
      $s =~ s/\\(?:x([0-9a-fA-F]{1,2})|([0-7]{1,3})|(.))/defined $1 ? chr hex $1 : defined $2 ? chr(oct($2) & 255) : $c{$3} \/\/ $3/gse;
      $quote->();
      $add->($s);
      next;
    }
    if ($$t =~ /\G\$?"/gc) { $quote->(); quoted($t, '"', $add); next }
    next if !$w && $$t =~ /\G#[^\n]*/gc;
    if ($$t =~ /\G[^\S\n]+/gc) { $flush->(); next }
    if ($$t =~ /\G\n/gc) {
      $end->();
      for my $d (splice @docs) {
        my ($x, $op) = @$d;
        my $tabs = $op eq '<<-' ? '\t*' : '';
        $$t =~ /\G(.*?)^$tabs\Q$x->{v}\E(?:\n|\z)/gcsm or ask();
        my $body = $1;
        pos($body) = 0;
        quoted(\$body, '', sub { }) unless $x->{e} || $x->{b};
      }
      next;
    }
    if ($$t =~ /\G&>>?/gc) { $flush->(); $redir = '>'; next }
    if ($$t =~ /\G[<>]\(/gc) {
      my $from = pos($$t) - 2;
      list($t, ')');
      $add->(substr($$t, $from, pos($$t) - $from), '$');
      $w->{p} = 1;
      next;
    }
    if ($$t =~ /\G(<<<|<<-?|<>|<&|<|>>|>&|>)[|!]?/gc) {
      my $op = $1;
      undef $w if $w && !$w->{e} && $w->{v} =~ /^(?:\d+|\{\w+\})$/;
      $flush->();
      ask() if $redir;
      $redir = $op;
      next;
    }
    if ($$t =~ /\G(?:&&|\|\||\|&|&[|!]|;;&?|;&|[;&|])/gc) { $end->(); next }
    if ($$t =~ /\G\(/gc) { $end->(); $paren++; next }
    if ($$t =~ /\G\)/gc) {
      $end->();
      if ($paren) { $paren--; next }
      next if $case > 0;
      ask() if !$close || @docs;
      return;
    }
    next if expansion($t, $add, 0);
    if ($$t =~ /\G([^\s\\'"\x60\$#<>&;|()]+|#)/gc) { $add->($1); next }
    ask(); # an unclosed quote
  }
}

my $cmd = do { local $/; <STDIN> } // '';
exit 0 unless $cmd =~ $WORD;
scan($cmd);
exit 0;
