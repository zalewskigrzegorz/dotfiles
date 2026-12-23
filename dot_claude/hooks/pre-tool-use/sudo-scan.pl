#!/usr/bin/perl
# Is sudo run by this shell command, or only mentioned in its text?
#   sudo-scan.pl [regex]   the same question for a rule of block-dangerous-commands.sh
# Command on stdin. Exit 0 = only mentioned (or absent); anything else = run, or
# not certain. The hook applies its rule on every non-zero exit, a crash included.
# With a regex the default is the other way round: text it matches passes only in a
# command known to do nothing with it but print, search, send or store it (carrier), and
# printed text only while the line runs nothing else that could pick it up ($loose, $unknown).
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

my $RULE = @ARGV ? qr/$ARGV[0]/m : undef;
# Print or search text; what they print may be picked up by the next command.
my %PRINT = set(qw(echo print printf rg grep egrep fgrep which type whence where whereis ls stat cat head tail wc cut tr uniq jq diff cmp tee pbcopy basename dirname));
# Run nothing from this line, but have no business with the matched text.
my %QUIET = set(qw(for select case test [ [[ : true false cd pwd set unset exit return break continue wait sleep mkdir touch date shift));
my $DANGER_VAR = qr/PAGER|EDITOR|VISUAL|SHELL|COMMAND|CMD|ENV|PROMPT|PS\d|BROWSER|ASKPASS|SSH|PATH|IFS|\[/i;
# Files that git or a shell reads on its own.
my $AUTORUN = qr/hook|husky|\.git\b|config|(?:rc|profile|env)$|(?:^|\/)(?:pre|post|prepare|commit)-/;
my ($loose, $said, $unknown) = (0, 0, 0); # matched text: printed or in a variable, only sent; a command that is not a carrier

my %written; # basenames of files this command writes: running one runs unseen text
my $steps = 0;

sub ask { exit 1 }

# Also without quotes and backslashes, as the hook's rm rule reads it.
sub hit {
  return 0 unless $RULE;
  my $s = join ' ', @_;
  (my $bare = $s) =~ tr/'"\\//d;
  return $s =~ $RULE || $bare =~ $RULE;
}

sub vals { return map { $_->{v} } @_ }

# How a command treats its text: '' = may run it, quiet = none expected, print, or
# send (stores or sends it, prints nothing). Second value: the words that must not match.
sub carrier {
  my ($n, @w) = @_;
  my @v = vals(@w);
  return '' if $v[0] =~ m{/} && $v[0] !~ m{(?:^|/)bin/[^/]+$};
  return ('quiet', @v) if $QUIET{$n};
  if ($PRINT{$n}) {
    return '' if $n =~ /^print/ && grep { /^-\w*[vPzsS]/ } @v;
    return '' if $n =~ /^(?:rg|[ef]?grep)$/ && grep { /^--(?:pre|filter|pager|view|hostname-bin)/ } @v;
    return ('print');
  }
  return ('send') if $n eq 'orch-mail' || $n eq 'voice-inbox';
  my $sub = $v[1] // '';
  if ($n eq 'git') {
    my $i = 1;
    $i += $v[$i] eq '-C' ? 2 : 1 while $i < @v && $v[$i] =~ /^(?:-C|--no-pager)$/;
    $sub = $v[$i] // '';
    return ('send', @v[ 0 .. $i ]) if $sub eq 'commit';
    return ('print', @v[ 0 .. $i ]) if $sub =~ /^(?:log|show|diff|grep|blame|tag)$/ && !grep { /^-O|^--(?:open|ext|textconv)/ } @v;
    return ('quiet', @v) if $sub =~ /^(?:add|status|push|fetch|branch|rev-parse|rev-list|ls-files)$/;
  }
  if ($n eq 'gh') {
    return ('print') if $sub =~ /^(?:issue|api|search|release|run)$/;
    return ('send') if $sub eq 'pr' && ($v[2] // '') =~ /^(?:create|comment|edit|review)$/;
    return ('print') if $sub eq 'pr' && ($v[2] // '') =~ /^(?:view|list|status|checks|diff|ready|close|reopen)$/;
  }
  if ($n eq 'tuios') {
    return ('send') if $sub =~ /^(?:send-agent-message|ask-human)$/;
    # Typed into Claude Code, where a prompt that starts with ! is a shell command.
    for my $i (2 .. $#w) {
      next if $v[ $i - 1 ] =~ /^(?:-[ws]|--(?:window|session|from|name|cwd|repo|model|grants))$/;
      return '' if $w[$i]{k} =~ /^\s*[!\$\x60]/;
    }
    return ('send') if $sub eq 'queue';
    if ($sub eq 'start-agent' && ($v[2] // '') eq 'claude') {
      for my $i (3 .. $#v - 1) {
        last if $v[$i] eq '--';
        if ($v[$i] eq '--prompt') { splice @v, $i, 2; last }
      }
      return ('send', @v);
    }
  }
  return '';
}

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
  my @set;
  while (@w && !$w[0]{q}) {
    if ($w[0]{v} =~ /^(\w+(?:\[[^\]]*\])?)\+?=/) { push @set, [ $1, $w[0] ] }
    elsif (!$RESERVED{ $w[0]{v} }) { last }
    shift @w;
  }
  for (grep { hit($_->[1]{v}) } @set) {
    ask() if @w || $_->[0] =~ $DANGER_VAR || $_->[1]{k} =~ /_\(|\x60/; # $(…) in a value can run later
    $loose = 1;
  }
  return unless @w;
  my ($c, @a) = @w;
  my $n = base($c->{v});
  ask() if (!$RULE && $n eq 'sudo') || $written{$n} || base($c->{k}) =~ /\$|\{\}/; # unknown command
  if ($RULE) {
    my ($kind, @head) = carrier($n, @w);
    if ($kind) {
      ask() if @head && hit(@head);
      if (hit(vals(@w))) { $kind eq 'print' ? $loose = 1 : ($said = 1) }
      $unknown = 1 if $n =~ /^(?:tee|cd)$/ && grep { $_->{v} =~ $AUTORUN } @a;
      return if $n ne 'tee';
    }
    # What these run is scanned below; other shells and languages have their own syntax.
    elsif (!$WRAP{$n} && !$EVAL{$n} && $n ne 'ssh' && $n !~ /^(?:ba|z|da|k)?sh$/) {
      ask() if hit(vals(@w));
      $unknown = 1;
    }
    # Text pasted into code is code: echo $X on the other side may run what X holds.
    $unknown = 1 if ($SHELL{$n} || $EVAL{$n} || $n eq 'ssh') && grep { $_->{k} =~ /\$/ } @a;
  }
  elsif ($DATA{$n}) { return }

  if ($WRAP{$n}) {
    ask() if $n eq 'env' && grep { $_->{v} =~ /^-\w*S|^--split/ } @a;
    ask() if $n eq 'xargs' && grep { !$_->{e} && is_exec(base($_->{v})) && !$WRAP{ base($_->{v}) } } @a;
    my ($in) = grep { $_->{v} !~ /^-/ } @a;
    $unknown = 1 if $n eq 'xargs' && !($in && $PRINT{ $in->{v} }); # may run what it reads
    for my $i (0 .. $#a) {
      if ($a[$i]{v} =~ /^-|^\w+=|^[\d.]+[smhd]?$/) { ask() if hit($a[$i]{v}); next }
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
    if ($RULE) {
      my ($i) = grep { $a[$_] == $script } 0 .. $#a;
      $i++ if $code;
      ask() if hit(vals(@a[ $i .. $#a ])); # a script and its arguments
      $unknown = 1 unless $code;
    }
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
      ask() if $RULE ? hit($o->{v}, $val) : "$o->{v} $val" =~ $WORD;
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
    ask() if !$RULE && $m eq 'sudo' && (!$x->{e} || $prev =~ /^(?:--|-(?:exec|ok)(?:dir)?)$/);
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
  my ($w, $redir, $piped, $fed, @cmd, @docs);
  my $start = pos $$t;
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
      elsif ($redir =~ />/) {
        ask() if hit("> $x->{v}");
        $unknown = 1 if $x->{v} =~ $AUTORUN;
        $written{ base($x->{v}) } = 1;
      }
      elsif (hit($x->{v})) { $loose = 1 }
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
    ask() if $piped && @c && hit("| $c[0]{v} "); # the rule for a download piped into a shell
    my $op = shift // '';
    $piped = $op =~ /\|/;
    $loose = 1 if $fed && !(@c && (carrier(base($c[0]{v}), @c))[0] eq 'print');
    $fed = $piped && $op ne '||' && hit(substr $$t, $start, pos($$t) - $start);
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
        $loose = 1 if hit($body);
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
    if ($$t =~ /\G(?:&&|\|\||\|&|&[|!]|;;&?|;&|[;&|])/gc) { $end->("$&"); next }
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
exit 0 unless $RULE || $cmd =~ $WORD;
if ($RULE) {
  alarm 3; # a slow match must not outlive the hook's own timeout
  ask() if $cmd =~ /\$\{\([^)]*[e%]|\@P\}/; # expansions that run the value
}
scan($cmd);
ask() if $unknown && ($loose || $said && grep { !/^(?:null|stdout|stderr|[\d-]+)$/ } keys %written);
exit 0;
