#!/usr/bin/env perl
# The HTTP server: the REST routes and the OpenAPI description beside the MCP
# tools. The API runs on the MockUA fixtures, the cache in a temp directory.
use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use FindBin;
use lib "$FindBin::Bin/lib";

BEGIN {
  $ENV{XDG_CACHE_HOME} = tempdir(CLEANUP => 1);
  require ArcTest;
  no warnings 'redefine';
  require WWW::MetaForge::ArcRaiders;
  *WWW::MetaForge::ArcRaiders::_build_ua = sub { ArcTest::ua() };
}

use Mojo::File qw(path);
use Mojo::Server;
use Test::Mojo;
use JSON::PP ();
use MCP::Constants ();
use FrozenClock;

my $app = Mojo::Server->new->load_app(path($FindBin::Bin, '..', 'bin', 'mcp-arcraiders-http')->to_string);
my $t = Test::Mojo->new($app);

subtest 'the info page names the source and the routes' => sub {
  $t->get_ok('/')->status_is(200)
    ->json_is('/source/name', 'MetaForge')
    ->json_is('/source/url', 'https://metaforge.app/arc-raiders')
    ->json_has('/endpoints/rest/item_sellers')
    ->json_has('/endpoints/rest/ermal')
    ->json_has('/endpoints/rest/hideout')
    ->json_has('/endpoints/rest/weekly_trials');
};

subtest 'the OpenAPI description' => sub {
  $t->get_ok('/openapi.json')->status_is(200);
  my $spec = $t->tx->res->json;

  like($spec->{info}{description}, qr{MetaForge, https://metaforge\.app/arc-raiders}, 'info names the source with the link');
  is($spec->{info}{'x-data-source'}{url}, 'https://metaforge.app/arc-raiders', 'and says so in a field of its own');

  my $map = (grep { $_->{name} eq 'map' } @{ $spec->{paths}{'/api/maps/{map}'}{get}{parameters} })[0];
  is_deeply($map->{schema}{enum}, [ WWW::MetaForge::ArcRaiders->maps ], 'the map enum is the list of the API object');
  ok((grep { $_ eq 'pendola-pass' } @{ $map->{schema}{enum} }), 'pendola-pass among them');

  ok(!(grep { $_->{name} eq 'type' } @{ $spec->{paths}{'/api/quests'}{get}{parameters} // [] }), 'quests take no type');

  for my $path ('/api/events', '/api/events/active') {
    my ($region) = grep { $_->{name} eq 'region' } @{ $spec->{paths}{$path}{get}{parameters} };
    is_deeply($region->{schema}{enum}, [qw(europe north-america oceania east-asia brazil all)], "$path takes a region");
  }

  for my $path (qw(/api/ermal /api/hideout /api/weekly-trials)) {
    ok($spec->{paths}{$path}{get}{operationId}, "$path is described");
  }
};

subtest 'every MCP tool has its REST route and OpenAPI path' => sub {
  my %route_of = (
    search_items => '/api/items', get_item_details => '/api/items/{name}',
    get_arcs => '/api/arcs', get_quests => '/api/quests', get_quest_details => '/api/quests/{quest}', get_traders => '/api/traders',
    find_item_seller => '/api/items/{name}/sellers',
    get_event_timers => '/api/events', get_active_events => '/api/events/active',
    get_map_data => '/api/maps/{map}', list_maps => '/api/maps',
    calculate_requirements => '/api/requirements',
    get_ermal => '/api/ermal', get_hideout => '/api/hideout', get_weekly_trials => '/api/weekly-trials',
  );
  my $spec = $t->get_ok('/openapi.json')->tx->res->json;
  my %tools = map { $_->name => 1 } @{ ArcTest::mcp()->server->tools };
  is_deeply([ sort keys %tools ], [ sort keys %route_of ], 'the table covers every tool');
  ok($spec->{paths}{$route_of{$_}}, "$_ has an OpenAPI path $route_of{$_}") for sort keys %route_of;
};

subtest 'MCP and OpenAPI take the same parameters' => sub {
  my $spec = $t->get_ok('/openapi.json')->tx->res->json;
  my %operation = map {
    my $item = $spec->{paths}{$_};
    map { ($item->{$_}{operationId} => $item->{$_}) } keys %$item;
  } keys %{ $spec->{paths} };
  my %operation_of = (
    search_items => 'searchItems', get_item_details => 'getItemDetails',
    get_arcs => 'getArcs', get_quests => 'getQuests', get_quest_details => 'getQuestDetails',
    get_traders => 'getTraders', find_item_seller => 'findItemSeller',
    get_event_timers => 'getEventTimers', get_active_events => 'getActiveEvents',
    get_map_data => 'getMapData', list_maps => 'listMaps',
    calculate_requirements => 'calculateRequirements',
    get_ermal => 'getErmal', get_hideout => 'getHideout', get_weekly_trials => 'getWeeklyTrials',
  );
  my $mcp = ArcTest::mcp();
  for my $name (sort keys %operation_of) {
    my $op = $operation{$operation_of{$name}};
    my @rest = map { $_->{name} } @{ $op->{parameters} // [] };
    if (my $body = $op->{requestBody}) {
      push @rest, keys %{ $body->{content}{'application/json'}{schema}{properties} };
    }
    my @mcp = keys %{ ArcTest::tool($mcp, $name)->input_schema->{properties} };
    # The seller route names the item in its path
    @mcp = map { $_ eq 'item_name' ? 'name' : $_ } @mcp;
    is_deeply([ sort @rest ], [ sort @mcp ], "$name");
  }
};

subtest 'REST: search_items parameters' => sub {
  my $mcp = ArcTest::mcp();
  for my $case (
    [ '?search=Adrenaline&includeComponents=true'  => { search => 'Adrenaline', includeComponents => 1 } ],
    [ '?search=Adrenaline&includeComponents=false' => { search => 'Adrenaline', includeComponents => 0 } ],
    [ '?search=Adrenaline&includeComponents=1'     => { search => 'Adrenaline', includeComponents => 1 } ],
  ) {
    my ($query, $args) = @$case;
    my $rest = $t->get_ok("/api/items$query")->status_is(200)->tx->res->json;
    is_deeply($rest, ArcTest::decode(ArcTest::call($mcp, 'search_items', $args)), "$query equals search_items");
  }
  my $short = $t->get_ok('/api/items?includeComponents=false')->tx->res->json;
  ok(!exists $short->[0]{components}, 'false gives the short form');
};

subtest 'REST: arcs without loot' => sub {
  my $mcp = ArcTest::mcp();
  my $rest = $t->get_ok('/api/arcs?include_loot=false')->status_is(200)->tx->res->json;
  is_deeply($rest, ArcTest::decode(ArcTest::call($mcp, 'get_arcs', { include_loot => 0 })), 'equals get_arcs');
  ok(!$rest->[0]{loot} || !@{ $rest->[0]{loot} }, 'no loot');
  my $with = $t->get_ok('/api/arcs')->tx->res->json;
  ok((grep { $_->{loot} && @{ $_->{loot} } } @$with), 'loot by default');
};

subtest 'non-ASCII text reaches REST and MCP clients intact' => sub {
  my $name = "Caf\x{e9} \x{2019}Raider\x{2019} \x{2013} \x{20ac}";
  no warnings 'redefine';
  require MCP::ArcRaiders;
  local *MCP::ArcRaiders::_item_sellers = sub { [ { trader => $name } ] };

  $t->get_ok('/api/items/anything/sellers')->status_is(200)
    ->content_type_like(qr{^application/json})
    ->json_is('/0/trader', $name);

  $t->post_ok('/mcp' => { Accept => 'application/json, text/event-stream' } => json => {
    jsonrpc => '2.0', id => 1, method => 'initialize',
    params  => { protocolVersion => '2025-06-18', capabilities => {}, clientInfo => { name => 't', version => '1' } },
  })->status_is(200);
  my $session = $t->tx->res->headers->header('Mcp-Session-Id');
  $t->post_ok('/mcp' => { Accept => 'application/json, text/event-stream', $session ? ('Mcp-Session-Id' => $session) : () } => json => {
    jsonrpc => '2.0', id => 2, method => 'tools/call',
    params  => { name => 'find_item_seller', arguments => { item_name => 'anything' } },
  })->status_is(200);
  my $text = $t->tx->res->json('/result/content/0/text');
  is(ArcTest::decode($text)->[0]{trader}, $name, 'over the HTTP transport') if defined $text;
  ok(defined $text, 'the MCP endpoint answered with JSON') or diag($t->tx->res->body);
};

subtest 'names with dots and slashes in a path' => sub {
  my @seen;
  no warnings 'redefine';
  local *MCP::ArcRaiders::_item_sellers = sub { push @seen, $_[1]; [ { trader => 'Lance' } ] };
  local *MCP::ArcRaiders::_quest_details = sub { push @seen, $_[1]; { name => $_[1] } };
  local *WWW::MetaForge::ArcRaiders::items = sub { my ($self, %p) = @_; push @seen, $p{search}; [] };

  for my $name ('Combat Mk. 1', 'Looting Mk. 3 (Cautious)', 'A.json', 'AC/DC Mk. 2', 'Either/Or') {
    (my $segment = $name) =~ s/([^A-Za-z0-9])/sprintf '%%%02X', ord $1/ge;
    for my $case (
      [ "/api/items/$segment/sellers" => 200 ],
      [ "/api/items/$segment"         => 404 ],    # the stubbed search finds nothing
      [ "/api/quests/$segment"        => 200 ],
    ) {
      my ($url, $status) = @$case;
      @seen = ();
      $t->get_ok($url)->status_is($status)->content_type_like(qr{^application/json});
      is_deeply(\@seen, [$name], "$url asks for '$name'");
    }
  }

  local *WWW::MetaForge::ArcRaiders::map_data = sub { my ($self, %p) = @_; push @seen, $p{map}; [] };
  @seen = ();
  $t->get_ok('/api/maps/no.such.map?category=arc')->status_is(404)->json_has('/error');
  is_deeply(\@seen, ['no.such.map'], 'the whole map id');
};

# MCP 0.15 hands the instructions out in the answer to server/discover; its
# initialize handshake of older protocol revisions carries none.
subtest 'the MCP endpoint names the source' => sub {
  my $version = MCP::Constants::PROTOCOL_VERSION();
  $t->post_ok('/mcp' => {
    Accept => 'application/json, text/event-stream', 'MCP-Protocol-Version' => $version, 'Mcp-Method' => 'server/discover',
  } => json => {
    jsonrpc => '2.0', id => 1, method => 'server/discover',
    params  => { _meta => {
      'io.modelcontextprotocol/protocolVersion'    => $version,
      'io.modelcontextprotocol/clientCapabilities' => {},
      'io.modelcontextprotocol/clientInfo'         => { name => 't', version => '1' },
    } },
  })->status_is(200)->json_like('/result/instructions', qr{MetaForge, https://metaforge\.app/arc-raiders});
};

subtest 'REST: requirements refuses bad input' => sub {
  my $mcp = ArcTest::mcp();
  my $tool = ArcTest::tool($mcp, 'calculate_requirements');
  my $agave = { item => 'Agave Juice' };
  for my $bad (
    { items => 'x' }, { items => [1] }, [1], {}, { items => [ {} ] }, { items => [ { item => 1 } ] },
    { items => [ { item => 'Agave Juice', count => 'two' } ] },
    { items => [$agave], base_only => 'false' },
  ) {
    my $label = JSON::PP->new->canonical->encode($bad);
    $t->post_ok('/api/requirements' => json => $bad)->status_is(400, "400 for $label")->json_has('/error');
    ok($tool->validate_input($bad), "the tool refuses it too") if ref $bad eq 'HASH';
  }
  for my $body ('{broken', '', 'null') {
    $t->post_ok('/api/requirements' => { 'Content-Type' => 'application/json' } => $body)
      ->status_is(400, "400 for '$body'")->json_has('/error');
  }
  $t->post_ok('/api/requirements' => json => { items => [$agave], base_only => \0 })->status_is(200)
    ->json_has('/requirements');
};

subtest 'the OpenAPI description of the requirements' => sub {
  my $spec = $t->get_ok('/openapi.json')->tx->res->json;
  my $post = $spec->{paths}{'/api/requirements'}{post};
  my $schema = $post->{requestBody}{content}{'application/json'}{schema};
  is_deeply($schema->{required}, ['items'], 'items is required');
  is_deeply($schema->{properties}{items}{items}{required}, ['item'], 'so is item');
  is($schema->{properties}{items}{items}{properties}{count}{default}, 1, 'count defaults to 1');
  ok(exists $schema->{properties}{base_only}{default} && !$schema->{properties}{base_only}{default}, 'base_only to false');
  ok($post->{responses}{400}, 'and bad input is answered with 400');
};

subtest 'REST: other bad input' => sub {
  $t->get_ok('/api/items?limit=abc')->status_is(400)->json_like('/error', qr/limit/);
  $t->get_ok('/api/maps/dam?category=nonsense')->status_is(400)->json_like('/error', qr/category must be one of/);
  $t->get_ok('/api/items?limit=')->status_is(200);
};

subtest 'REST: upstream failures' => sub {
  my @cases = (
    [ 'API request failed: 404 Not Found (GET https://example.test/x)' => 404 ],
    [ 'API request failed: 503 Service Unavailable (GET https://example.test/x)' => 502 ],
    [ "API request failed: 500 Can't connect (GET https://example.test/x)" => 502 ],
    [ 'Failed to parse JSON response: garbage' => 502 ],
    [ 'the pagination stopped after 100 pages, the answer is incomplete (GET /x)' => 502 ],
    [ 'something else broke' => 500 ],
  );
  no warnings 'redefine';
  for my $case (@cases) {
    my ($message, $status) = @$case;
    local *WWW::MetaForge::ArcRaiders::traders = sub { die "$message\n" };
    $t->get_ok('/api/traders')->status_is($status)->content_type_like(qr{^application/json})->json_has('/error');
    $t->content_unlike(qr/example\.test|garbage|something else/, 'without the details');
  }
  $t->get_ok('/api/maps/nowhere?category=arc')->status_is(404)->json_has('/error');
};

subtest 'REST: boolean parameters' => sub {
  for my $off (qw(0 false no off OFF)) {
    $t->get_ok("/api/arcs?include_loot=$off")->status_is(200);
    ok(!(grep { $_->{loot} && @{ $_->{loot} } } @{ $t->tx->res->json }), "include_loot=$off is false");
    ok(!exists $t->get_ok("/api/items?includeComponents=$off")->tx->res->json->[0]{components}, "includeComponents=$off is false");
    is_deeply($t->get_ok("/api/weekly-trials?include_all=$off")->tx->res->json,
      $t->get_ok('/api/weekly-trials')->tx->res->json, "include_all=$off is false");
  }
  ok((grep { $_->{loot} && @{ $_->{loot} } } @{ $t->get_ok('/api/arcs?include_loot=')->tx->res->json }), 'an empty include_loot is the default');
  ok(!exists $t->get_ok('/api/items?includeComponents=')->tx->res->json->[0]{components}, 'an empty includeComponents too');
  is_deeply($t->get_ok('/api/weekly-trials?include_all=')->tx->res->json,
    $t->get_ok('/api/weekly-trials')->tx->res->json, 'and an empty include_all');
};

subtest 'unknown paths below /api' => sub {
  for my $url (qw(/api /api/ /api/nope /api/maps/a/b /api/events/never)) {
    $t->get_ok($url)->status_is(404)->content_type_like(qr{^application/json})->json_is('/error', 'Not found');
  }
  $t->post_ok('/api/nope' => json => {})->status_is(404)->json_is('/error', 'Not found');
};

subtest 'the containers run in production mode' => sub {
  for my $file (qw(Dockerfile docker-compose.example.yml)) {
    like(path($FindBin::Bin, '..', $file)->slurp, qr/"daemon",\s*"-m",\s*"production"/, $file);
  }
};

subtest 'the OpenAPI error answers' => sub {
  my $spec = $t->get_ok('/openapi.json')->tx->res->json;
  my @bad_input = qw(/api/events /api/events/active /api/hideout /api/items /api/maps/{map} /api/requirements);
  my @got = grep { my $p = $spec->{paths}{$_}; grep { $p->{$_}{responses}{400} } keys %$p } sort keys %{ $spec->{paths} };
  is_deeply(\@got, \@bad_input, '400 where bad input is answered with it');
  my @without = grep { my $p = $spec->{paths}{$_}; grep { !$p->{$_}{responses}{502} } keys %$p } sort keys %{ $spec->{paths} };
  is_deeply(\@without, ['/api/maps'], '502 wherever MetaForge is asked');
};

subtest 'REST: empty level and region mean none' => sub {
  is_deeply($t->get_ok('/api/hideout?level=')->status_is(200)->tx->res->json,
    $t->get_ok('/api/hideout')->tx->res->json, 'level=');
  for my $path ('/api/events', '/api/events/active') {
    FrozenClock::at('2026-11-03T08:30:00', sub {
      is_deeply($t->get_ok("$path?region=")->status_is(200)->tx->res->json,
        $t->get_ok($path)->tx->res->json, "$path?region=");
    });
  }
};

subtest 'a negative count is refused' => sub {
  my $bad = { items => [ { item => 'Agave Juice', count => -5 } ] };
  my $tool = ArcTest::tool(ArcTest::mcp(), 'calculate_requirements');
  ok($tool->validate_input($bad), 'by the tool');
  ok(!$tool->validate_input({ items => [ { item => 'Agave Juice', count => 0 } ] }), 'zero is not negative');
  $t->post_ok('/api/requirements' => json => $bad)->status_is(400)->json_like('/error', qr/count/);
  my $count = $t->get_ok('/openapi.json')->tx->res->json->{paths}{'/api/requirements'}{post}
    {requestBody}{content}{'application/json'}{schema}{properties}{items}{items}{properties}{count};
  is($count->{minimum}, 0, 'and the description says so');
};

subtest 'REST answers like the tools' => sub {
  my $mcp = ArcTest::mcp();
  for my $case (
    [ '/api/ermal'                           => 'get_ermal',          {} ],
    [ '/api/hideout?station=weapon-bench'    => 'get_hideout',        { station => 'weapon-bench' } ],
    [ '/api/hideout?level=2'                 => 'get_hideout',        { level => 2 } ],
    [ '/api/weekly-trials'                   => 'get_weekly_trials',  {} ],
    [ '/api/weekly-trials?include_all=1'     => 'get_weekly_trials',  { include_all => 1 } ],
    [ '/api/arcs'                            => 'get_arcs',           {} ],
    [ '/api/traders'                         => 'get_traders',        {} ],
    [ '/api/items/Adrenaline%20Shot/sellers' => 'find_item_seller',   { item_name => 'Adrenaline Shot' } ],
    [ '/api/items/Anvil%20II/sellers'        => 'find_item_seller',   { item_name => 'Anvil II' } ],
    [ '/api/quests'                          => 'get_quests',         {} ],
    [ '/api/quests?trader=Celeste&name=journals' => 'get_quests',     { trader => 'Celeste', name => 'journals' } ],
    [ '/api/quests/a-bad-feeling'            => 'get_quest_details',  { quest => 'a-bad-feeling' } ],
    [ '/api/items/Adrenaline%20Shot'         => 'get_item_details',   { name => 'Adrenaline Shot' } ],
    [ '/api/maps/pendola-pass?category=arc'  => 'get_map_data',       { map => 'pendola-pass', category => 'arc' } ],
  ) {
    my ($url, $tool, $args) = @$case;
    my $rest = $t->get_ok($url)->status_is(200)->tx->res->json;
    is_deeply($rest, ArcTest::decode(ArcTest::call($mcp, $tool, $args)), "$url equals $tool");
  }
};

subtest 'REST: quests over all pages' => sub {
  $t->get_ok('/api/quests')->status_is(200);
  is(scalar @{ $t->tx->res->json }, 123, '123 quests');
  ok(!exists $t->tx->res->json->[0]{manifest}, 'as the short overview');
  $t->get_ok('/api/quests/a-bad-feeling')->status_is(200)->json_has('/manifest');
  $t->get_ok('/api/quests/nope')->status_is(404);
};

subtest 'REST: events by region' => sub {
  FrozenClock::at('2026-11-03T08:30:00', sub { $t->get_ok('/api/events?region=oceania')->status_is(200) });
  ok(scalar @{ $t->tx->res->json }, 'events');
  ok(exists $t->tx->res->json->[0]{region}, 'with a region field');
  $t->get_ok('/api/events/active?region=mars')->status_is(400)->json_like('/error', qr/region must be one of/);
  $t->get_ok('/api/events?region=mars')->status_is(400);
};

subtest 'REST: item sellers' => sub {
  $t->get_ok('/api/items/Nothing%20At%20All/sellers')->status_is(404)->json_has('/error');
};

subtest 'REST: hideout errors' => sub {
  $t->get_ok('/api/hideout?station=nowhere')->status_is(404)->json_like('/error', qr/nowhere/);
  $t->get_ok('/api/hideout?level=x')->status_is(400);
  $t->get_ok('/api/hideout?station=scrappy&level=9')->status_is(404);
};

subtest 'REST: map data' => sub {
  $t->get_ok('/api/maps/pendola-pass?category=locations&subcategory=extraction')->status_is(200)
    ->json_is('/0/name', 'Reckless Transceiver');
  $t->get_ok('/api/maps/dam')->status_is(400);
  $t->get_ok('/api/maps/dam?category=arc&search=nothing-like-this')->status_is(404);
};

subtest 'REST: requirements' => sub {
  $t->post_ok('/api/requirements' => json => { items => [{ item => 'Agave Juice', count => 2 }] })->status_is(200)
    ->json_is('/requirements/0/item', 'Agave')
    ->json_is('/requirements/0/count', 2)
    ->json_is('/missing/0/reason', 'material_not_found');
};

done_testing;
