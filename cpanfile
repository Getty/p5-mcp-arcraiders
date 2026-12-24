requires 'perl', '5.020';
requires 'JSON::MaybeXS', '1.004000';
requires 'MCP', '0.15';
requires 'Moo';
requires 'Mojolicious', '9.41';
requires 'POSIX';
requires 'namespace::clean';
requires 'WWW::MetaForge', '0.100';

on 'test' => sub {
  requires 'DateTime';
  requires 'File::Temp';
  requires 'HTTP::Response';
  requires 'LWP::UserAgent';
  requires 'Path::Tiny';
  requires 'Test::More', '0.98';
};
