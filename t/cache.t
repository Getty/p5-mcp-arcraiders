#!/usr/bin/env perl
# Every cached answer has a lifetime, so a long-running server sees new data.
# The clock is shifted instead of waiting; the real api and cache of the
# server are used, only the user agent is the MockUA.
use strict;
use warnings;

our $NOW;
BEGIN {
  # Before anything that calls time() is compiled. Start a day before the
  # trial window of the fixture ends, so weekly trials can be served cached.
  $NOW = 1793700000 - 86400;
  *CORE::GLOBAL::time = sub () { $NOW };
}

use Test::More;
use FindBin;
use File::Temp qw(tempdir);

use lib "$FindBin::Bin/lib";
use ArcTest;

my $dir = tempdir(CLEANUP => 1);
local $ENV{XDG_CACHE_HOME} = $dir;
local $ENV{LOCALAPPDATA}   = $dir;

my $ua = ArcTest::ua();
no warnings 'redefine';
local *WWW::MetaForge::ArcRaiders::_build_ua = sub { $ua };

sub requests { return scalar(my @r = $ua->requests) }

my $mcp = MCP::ArcRaiders->new;

my @cases = (
  [ search_items      => { search => 'Anvil' },                     6 * 3600 ],
  [ get_arcs          => {},                                        6 * 3600 ],
  [ get_quests        => {},                                        6 * 3600 ],
  [ get_hideout       => {},                                        6 * 3600 ],
  [ get_map_data      => { map => 'dam', category => 'locations' }, 6 * 3600 ],
  [ get_traders       => {},                                        3600 ],
  [ get_weekly_trials => {},                                        900 ],
);

for my $case (@cases) {
  my ($tool, $args, $lifetime) = @$case;
  subtest "$tool is fetched again after $lifetime s" => sub {
    $mcp->cache->clear;
    local $NOW = $NOW;
    ArcTest::call($mcp, $tool, $args);
    my $first = requests();

    $NOW += $lifetime - 1;
    ArcTest::call($mcp, $tool, $args);
    is(requests(), $first, 'served from the cache within the lifetime');

    $NOW += 2;
    ArcTest::call($mcp, $tool, $args);
    cmp_ok(requests(), '>', $first, 'fetched again after it');
  };
}

subtest 'calculate_requirements loads the items again after their lifetime' => sub {
  $mcp->cache->clear;
  local $NOW = $NOW;
  my $args = { items => [ { item => 'Advanced Electrical Components' } ] };
  ArcTest::call($mcp, 'calculate_requirements', $args);

  # WWW::MetaForge 0.100 keeps its item index for the life of the object.
  plan skip_all => 'this WWW::MetaForge keeps the item index without a lifetime'
    unless $mcp->api->_items_cache->{fetched};

  my $first = requests();
  $NOW += 6 * 3600 - 1;
  ArcTest::call($mcp, 'calculate_requirements', $args);
  is(requests(), $first, 'index used within the lifetime');

  $NOW += 2;
  ArcTest::call($mcp, 'calculate_requirements', $args);
  cmp_ok(requests(), '>', $first, 'items loaded again after it');
};

done_testing;
