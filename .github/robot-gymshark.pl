#!/usr/bin/perl
# Robot Gymshark para la Dealer Sports App (/drops/).
# Gymshark no deja que la app lea su tienda desde el teléfono, así que este robot (GitHub, cada 3 horas)
# lee sus páginas públicas y deja todo en drops/gymshark.json:
#   - Coming Soon: lo que va a salir, con su fecha de lanzamiento y si hay acceso anticipado (tier 4).
#   - New Releases: lo más nuevo.
#   - Drops pedidos: las páginas que pongas en drops/gymshark-vigilar.txt (una dirección por línea).
#   - Novedades: páginas o colecciones nuevas en la portada (colaboraciones, campañas).
# Solo lee páginas públicas. No compra ni arma carritos: eso lo haces tú en la app.
use strict; use warnings; use utf8;
use JSON::PP;
use POSIX qw(strftime);

my $DIR = $ARGV[0] || 'drops';
my $OUT = "$DIR/gymshark.json";
my $UA  = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36';
my $DOM = 'https://www.gymshark.com';
my $J   = JSON::PP->new->canonical->utf8;

sub bajar { my $url = shift;
  for my $i (1..3) {
    my $html = `curl -s -L --compressed --max-time 60 -A '$UA' -H 'Accept-Language: en-US,en;q=0.9' '$url'`;
    return $html if $? == 0 && length($html) > 20000 && $html =~ /__NEXT_DATA__/;
    sleep 5 * $i;
  }
  warn "No se pudo leer $url\n"; return undef;
}
sub datos { my $html = shift // return undef;
  my ($j) = $html =~ /<script id="__NEXT_DATA__"[^>]*>(.*?)<\/script>/s or return undef;
  my $d = eval { JSON::PP->new->utf8->decode($j) }; return $d; }
# todos los productos de una página (cualquier objeto con title, handle y availableSizes)
sub prendas { my $d = shift // return (); my (@out, %ya);
  my $w; $w = sub { my $x = shift;
    if (ref $x eq 'HASH') {
      if (defined $x->{handle} && defined $x->{title} && ref $x->{availableSizes} eq 'ARRAY') { push @out, $x unless $ya{$x->{handle}}++; return; }
      $w->($_) for values %$x;
    } elsif (ref $x eq 'ARRAY') { $w->($_) for @$x; } };
  $w->($d->{props}{pageProps} // $d); return @out; }

my @ORDEN = qw(XXS XS S M L XL XXL 3XL 4XL 5XL);
my %POS; @POS{@ORDEN} = 0..$#ORDEN;
sub convertir { my ($h, $col, $conPiezas) = @_;
  my ($sale) = map { /^coming-soon:(.+)$/ ? uc($1) : () } @{$h->{collections} || []};
  $sale =~ s/T(\d\d:\d\d:\d\d)\+00:00$/T$1Z/ if $sale;
  my ($tier) = map { /^early-access[^:]*:(tier-\d)$/ ? $1 : () } @{$h->{collections} || []};
  my $colour = $h->{colour} // '';
  my @fotos = map { { src => $_->{src} } } grep { $_->{src} } @{$h->{media} || []};
  @fotos = ({ src => $h->{featuredMedia}{src} }) if !@fotos && ref $h->{featuredMedia} eq 'HASH' && $h->{featuredMedia}{src};
  @fotos = @fotos[0 .. ($#fotos < 7 ? $#fotos : 7)];
  my @tallas = sort { ($POS{uc $a->{size}} // 99) <=> ($POS{uc $b->{size}} // 99) } @{$h->{availableSizes}};
  my $antes = ($h->{compareAtPrice} // '') =~ /^[\d.]+$/ ? sprintf('%.2f', $h->{compareAtPrice}) : undef;
  my @vars = map { my $v = { id => $_->{id} + 0, option1 => $colour, option2 => uc($_->{size} // ''),
      available => ($_->{inStock} ? JSON::PP::true : JSON::PP::false), price => sprintf('%.2f', $_->{price} // $h->{price} // 0),
      compare_at_price => $antes, featured_image => ($fotos[0] || undef) };
    $v->{inventory_quantity} = ($_->{inventoryQuantity} // 0) + 0 if $conPiezas; $v } grep { $_->{id} } @tallas;
  return undef unless @vars;
  my @tags = ($col); push @tags, 'sale:' . $sale if $sale; push @tags, 'acceso:' . $tier if $tier;
  return { handle => $h->{handle}, title => $h->{title}, tags => \@tags, col => [$col],
    images => \@fotos, variants => \@vars, sale => $sale, acceso => $tier,
    options => [ { name => 'Color', values => [$colour] }, { name => 'Talla', values => [ map { $_->{option2} } @vars ] } ] };
}

# lo que había antes (para saber qué es nuevo)
my $antes = {};
if (open my $f, '<:raw', $OUT) { local $/; my $t = <$f>; close $f; $antes = eval { $J->decode($t) } || {}; }

my (@prods, %porHandle, @cols);
my $agregar = sub { my ($col, $titulo, $hits, $conPiezas) = @_; my $n = 0;
  for my $h (@$hits) { my $p = convertir($h, $col, $conPiezas) or next; $n++;
    if (my $ya = $porHandle{$p->{handle}}) { push @{$ya->{col}}, $col unless grep { $_ eq $col } @{$ya->{col}}; push @{$ya->{tags}}, $col unless grep { $_ eq $col } @{$ya->{tags}}; next; }
    $porHandle{$p->{handle}} = $p; push @prods, $p; }
  push @cols, { id => $col, t => $titulo, n => $n }; return $n; };

my $leidas = 0;
my $cs = datos(bajar("$DOM/collections/coming-soon"));
if ($cs) { $leidas++; $agregar->('coming-soon', 'Coming Soon', [prendas($cs)], 1); }
my $nr = datos(bajar("$DOM/collections/new-releases"));
if ($nr) { $leidas++; $agregar->('new-releases', 'New Releases', [prendas($nr)], 0); }
die "No se pudo leer Gymshark (ni Coming Soon ni New Releases). No cambio nada.\n" unless $leidas;

# páginas que me pediste vigilar (drops/gymshark-vigilar.txt)
my @vig;
if (open my $f, '<:encoding(UTF-8)', "$DIR/gymshark-vigilar.txt") { while (<$f>) { s/#.*//; s/^\s+|\s+$//g; push @vig, $_ if m{^https?://}; } close $f; }
if (@vig) { my @hits; for my $u (@vig) { push @hits, prendas(datos(bajar($u))); sleep 2; }
  $agregar->('vigilar', 'Drops pedidos', \@hits, 1); }

# novedades en la portada: páginas de campaña y colaboraciones nuevas
my %enl;
if (my $home = bajar("$DOM/")) {
  while ($home =~ m{(?:href="|"(?:url|href|link|slug)":")(?:https://www\.gymshark\.com)?/(pages|collections)/([a-z0-9-]+)}g) {
    my ($tipo, $h) = ($1, $2);
    next if $tipo eq 'pages' && $h =~ /^(about-us|terms|privacy|cookie|modern-slavery|sustainability|reviews-policy|refer-a-friend|studentbeans|commitment-to-accessibility|gymshark-factory-list|gymshark-loyalty|lifting-clubs|sign-up|shop-(wo)?men|gifting|submit-a-fake|stores)/;
    next if $tipo eq 'collections' && $h !~ /(^|-)x(-|$)|collab|coming|launch|drop|release|early|exclusive/;
    $enl{"/$tipo/$h"} = 1;
  }
}
my @enlaces = sort keys %enl;
my %viejos = map { $_ => 1 } @{$antes->{enlaces} || []};
my $hoy = strftime('%Y-%m-%d', gmtime);
my @novedades = @{$antes->{novedades} || []};
if (@{$antes->{enlaces} || []}) {
  for my $e (@enlaces) { next if $viejos{$e}; (my $t = $e) =~ s{^/(pages|collections)/}{}; $t =~ s/-/ /g;
    unshift @novedades, { t => $t, url => $DOM . $e, fecha => $hoy }; }
}
@novedades = grep { $_->{fecha} ge strftime('%Y-%m-%d', gmtime(time - 30 * 86400)) } @novedades;
@novedades = @novedades[0 .. ($#novedades < 19 ? $#novedades : 19)];
@enlaces = @{$antes->{enlaces}} if !%enl && $antes->{enlaces}; # si no se pudo leer la portada, se queda lo de antes

# nota para la app
my @prox = sort { $a->{sale} cmp $b->{sale} } grep { $_->{sale} && $_->{sale} gt strftime('%Y-%m-%dT%H:%M:%SZ', gmtime) } @prods;
my $ncs = (grep { $_->{id} eq 'coming-soon' } @cols)[0]{n} // 0;
my $nota = $ncs ? "Coming Soon: $ncs " . ($ncs == 1 ? 'producto' : 'productos') . " por salir." : 'Gymshark no tiene nada en Coming Soon ahorita.';
$nota .= ' Hay acceso anticipado para ' . uc($prox[0]{acceso}) . ' (una hora antes, con tu cuenta).' if @prox && $prox[0]{acceso};
$nota .= ' Arma tu carrito y toca Lanzar a la hora del drop: antes de esa hora Gymshark marca el link como no disponible.' if $ncs;

my $nuevo = { nota => $nota, colecciones => \@cols, products => \@prods, enlaces => \@enlaces, novedades => \@novedades };
my %sinFecha = %$antes; delete $sinFecha{actualizado};
if (%sinFecha && $J->encode(\%sinFecha) eq $J->encode($nuevo)) { print "Sin cambios.\n"; exit 0; }
$nuevo->{actualizado} = strftime('%Y-%m-%d %H:%M UTC', gmtime) . ' (robot)';
open my $o, '>:raw', $OUT or die "No pude escribir $OUT: $!\n";
print $o JSON::PP->new->canonical->utf8->pretty->encode($nuevo); close $o;
printf "Listo: %d productos (%s). Novedades: %d.\n", scalar(@prods), join(', ', map { "$_->{t} $_->{n}" } @cols), scalar(@novedades);
