#!/usr/bin/perl

# Unit testing for PPI::Token::Whitespace

use lib 't/lib';
use PPI::Test::pragmas;
use PPI::Token::Whitespace ();
use Test::More tests => 75 + ( $ENV{AUTHOR_TESTING} ? 1 : 0 );
use Helper 'safe_new';

sub slash_token_is;

TIDY: {
	my $ws1 = PPI::Token::Whitespace::->new( "   " );
	is $ws1->length, "3";
	ok $ws1->tidy;
	is $ws1->length, "3";
	my $ws2 = PPI::Token::Whitespace::->new( "   \n" );
	is $ws2->length, "4";
	ok $ws2->tidy;
	is $ws2->length, "0";
}

MATCH_AFTER_STATEMENT_BLOCK: {
	# After the } of a block that ends a statement, or that a word like grep
	# takes, perl expects a term, so a / there starts a match.
	slash_token_is "{ 1 }\n/x/ and print;",        "Regexp::Match", "/x/";
	slash_token_is '{ 1 }/x/ and print;',          "Regexp::Match", "/x/";
	slash_token_is 'BEGIN { 1 } /x/ and print;',   "Regexp::Match", "/x/";
	slash_token_is 'L: { 1 } /x/ and print;',      "Regexp::Match", "/x/";
	slash_token_is 'map { 0 } /z/',                "Regexp::Match", "/z/";
	slash_token_is '@a = grep { 1 } /(x)/;',       "Regexp::Match", "/(x)/";
	slash_token_is 'if ($y) { 1 } /x/ and print;', "Regexp::Match", "/x/";
	slash_token_is 'if ($y) { 1 } else { 2 } /x/ and print;',
	  "Regexp::Match", "/x/";
	slash_token_is 'for my $i (@y) { 1 } /x/ and print;',
	  "Regexp::Match", "/x/";
	slash_token_is 'foreach $i (@y) { 1 } /x/ and print;',
	  "Regexp::Match", "/x/";
	slash_token_is 'sub f { 1 } /x/ and print;',         "Regexp::Match", "/x/";
	slash_token_is 'sub g ($) { 1 } /x/ and print;',     "Regexp::Match", "/x/";
	slash_token_is 'sub h :lvalue { 1 } /x/ and print;', "Regexp::Match", "/x/";
	$TODO = "misparse of a / after a statement block as a division";
	slash_token_is '{ { 1 } /x/ and print; }',           "Regexp::Match", "/x/";
	slash_token_is 'package B 1.2 { } /x/ and print;',   "Regexp::Match", "/x/";
	undef $TODO;

	# Subscripts, dereferences, anonymous subs and do blocks are terms, so a
	# / after them divides.
	slash_token_is '$z = $h{a} / 2;',            Operator => "/";
	slash_token_is '$z = $h{a}{b} / 2;',         Operator => "/";
	slash_token_is '$z = @{$r} / 2;',            Operator => "/";
	slash_token_is '$z = @{$r}{qw( a b )} / 2;', Operator => "/";
	slash_token_is '$z = do { 1 } / 2;',         Operator => "/";
	slash_token_is '$z = sub { 1 } / 2;',        Operator => "/";
	slash_token_is '$z = sub ($) { 1 } / 2;',    Operator => "/";
	slash_token_is '$z = $h{a} // 2;',           Operator => "//";
}

sub slash_token_is {
	my ( $code, $class, $content ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my $document = safe_new \$code;
	my $slash    = $document->find_first(
		sub { $_[1]->isa("PPI::Token") and $_[1]->content =~ m{^/} } );
	( my $name = $code ) =~ s/\n/\\n/g;
	is_deeply [ ref $slash, $slash->content ],
	  [ "PPI::Token::$class", $content ],
	  $name;
	return;
}
