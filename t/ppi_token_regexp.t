#!/usr/bin/perl

use strict;

use lib 't/lib';
use PPI::Test::pragmas;

# Execute the tests
use Test::More tests => 31 + ($ENV{AUTHOR_TESTING} ? 1 : 0);
use B qw( perlstring );

use lib 't/lib';
use Helper qw( check_with safe_new );

sub test_statement;
sub LAST_DOC;

my $LAST_DOC;

run();

sub run {
	check_with "m{a}i", sub {
		my $qr = $_->find_first( 'Token::Regexp' );
		ok $qr, 'found qr token';
		is $qr->get_match_string,      "a",   "sucessfully retrieved match string";
		is $qr->get_substitute_string, undef, "substitute string method exists but returns undef";
		ok $qr->get_modifiers->{i}, "regex modifiers can be queried";
		is( ( $qr->get_delimiters )[0], "{}", "delimiters can be retrieved" );
	};
	check_with "s{a}{b}i", sub {
		my $qr = $_->find_first( 'Token::Regexp' );
		ok $qr, 'found qr token';
		is $qr->get_substitute_string, "b", "substitute string can be extracted";
	};

	$TODO = "GH#487: a comment between the parts ends the token";
	test_statement <<'CODE',
$v =~ s[a]   # c
    [b]g;
CODE
	  [
		"PPI::Statement"                 => "\$v =~ s[a]   # c\n    [b]g;",
		"PPI::Token::Symbol"             => '$v',
		"PPI::Token::Operator"           => "=~",
		"PPI::Token::Regexp::Substitute" => "s[a]   # c\n    [b]g",
		"PPI::Token::Structure"          => ";",
	  ],
	  "comment between s[] parts stays in the token";
	is LAST_DOC->find_first("PPI::Token::Regexp")->get_substitute_string, "b",
	  "substitute string after a comment";

	test_statement <<"CODE",
s{a} # c
{b};
CODE
	  [
		"PPI::Statement"                 => "s{a} # c\n{b};",
		"PPI::Token::Regexp::Substitute" => "s{a} # c\n{b}",
		"PPI::Token::Structure"          => ";",
	  ],
	  "comment between s{} parts stays in the token";
	is LAST_DOC->find_first("PPI::Token::Regexp")->get_substitute_string, "b",
	  "substitute string in braces after a comment";

	test_statement <<"CODE",
s{a} # c
/b/;
CODE
	  [
		"PPI::Statement"                 => "s{a} # c\n/b/;",
		"PPI::Token::Regexp::Substitute" => "s{a} # c\n/b/",
		"PPI::Token::Structure"          => ";",
	  ],
	  "comment before an unbraced second part stays in the token";
	is LAST_DOC->find_first("PPI::Token::Regexp")->get_substitute_string, "b",
	  "unbraced substitute string after a comment";

	test_statement <<"CODE",
s[a] # c1
# c2
[b];
CODE
	  [
		"PPI::Statement"                 => "s[a] # c1\n# c2\n[b];",
		"PPI::Token::Regexp::Substitute" => "s[a] # c1\n# c2\n[b]",
		"PPI::Token::Structure"          => ";",
	  ],
	  "two comment lines between s[] parts stay in the token";
	is LAST_DOC->find_first("PPI::Token::Regexp")->get_substitute_string, "b",
	  "substitute string after two comment lines";

	test_statement <<"CODE",
tr[a] # c
[b];
CODE
	  [
		"PPI::Statement"                    => "tr[a] # c\n[b];",
		"PPI::Token::Regexp::Transliterate" => "tr[a] # c\n[b]",
		"PPI::Token::Structure"             => ";",
	  ],
	  "comment between tr[] parts stays in the token";
	is LAST_DOC->find_first("PPI::Token::Regexp")->get_substitute_string, "b",
	  "replacement list after a comment";
	undef $TODO;
}

sub one_line_explain {
	my ($data) = @_;
	my @explain = explain $data;
	s/\n//g for @explain;
	return join "", @explain;
}

sub main_level_line {
	return "" if not $TODO;
	my @outer_final;
	my $level = 0;
	while ( my @outer = caller( $level++ ) ) {
		@outer_final = @outer;
	}
	return "l $outer_final[2] - ";
}

sub test_statement {
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my ( $code, $expected, $msg ) = @_;
	$msg = perlstring $code if !defined $msg;

	my $d      = safe_new \$code;
	my $tokens = $d->find( sub { $_[1]->significant } );
	$tokens = [ map { ref($_), $_->content } @$tokens ];

	if ( $expected->[0] !~ /^PPI::Statement/ ) {
		$expected = [ "PPI::Statement", $code, @$expected ];
	}
	my $ok = is_deeply( $tokens, $expected, main_level_line . $msg );
	if ( !$ok ) {
		diag ">>> $code -- $msg\n";
		diag one_line_explain $tokens;
		diag one_line_explain $expected;
	}

	return $LAST_DOC = $d;
}

sub LAST_DOC { $LAST_DOC }

1;
