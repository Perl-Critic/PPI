#!/usr/bin/perl

# Unit testing for PPI::Token::Number::Version

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 2241 + ($ENV{AUTHOR_TESTING} ? 1 : 0);

use PPI ();
use PPI::Singletons qw( %KEYWORDS %OPERATOR %QUOTELIKE );
use Helper 'safe_new';

sub v_tokens_are;


LITERAL: {
	my $doc1 = new_ok( 'PPI::Document' => [ \'1.2.3.4'  ] );
	my $doc2 = new_ok( 'PPI::Document' => [ \'v1.2.3.4' ] );
	isa_ok( $doc1->child(0), 'PPI::Statement' );
	isa_ok( $doc2->child(0), 'PPI::Statement' );
	isa_ok( $doc1->child(0)->child(0), 'PPI::Token::Number::Version' );
	isa_ok( $doc2->child(0)->child(0), 'PPI::Token::Number::Version' );

	my $literal1 = $doc1->child(0)->child(0)->literal;
	my $literal2 = $doc2->child(0)->child(0)->literal;
	is( length($literal1), 4, 'The literal length of doc1 is 4' );
	is( length($literal2), 4, 'The literal length of doc1 is 4' );
	is( $literal1, $literal2, 'Literals match for 1.2.3.4 vs v1.2.3.4' );
}


VSTRING_ENDS_CORRECTLY: {
	my @tests = (
		(
			map {
				{
					desc=>"no . in 'v49$_', so not a version string",
					code=>"v49$_",
					expected=>[ 'PPI::Token::Word' => "v49$_" ],
				}
			} (
				'x3', # not fooled by faux x operator with operand
				'e10', # not fooled by faux scientific notation
				keys %KEYWORDS,
			),
		),
		(
			map {
				{
					desc => "version string in 'v49.49$_' stops after number",
					code => "v49.49$_",
					expected => [
						'PPI::Token::Number::Version' => 'v49.49',
						get_class($_) => $_,
					],
				},
			} (
				keys %KEYWORDS,
			),
		),
		(
			map {
				{
					desc => "version string in '49.49.49$_' stops after number",
					code => "49.49.49$_",
					expected => [
						'PPI::Token::Number::Version' => '49.49.49',
						get_class($_) => $_,
					],
				},
			} (
				keys %KEYWORDS,
			),
		),
		{
			desc => 'version string, x, and operand',
			code => 'v49.49.49x3',
			expected => [
				'PPI::Token::Number::Version' => 'v49.49.49',
				'PPI::Token::Operator' => 'x',
				'PPI::Token::Number' => '3',
			],
		},
	);
	for my $test ( @tests ) {
		my $code = $test->{code};

		my $d = safe_new \$test->{code};
		my $tokens = $d->find( sub { 1; } );
		$tokens = [ map { ref($_), $_->content() } @$tokens ];
		my $expected = $test->{expected};
		unshift @$expected, 'PPI::Statement', $test->{code};
		my $ok = is_deeply( $tokens, $expected, $test->{desc} );
		if ( !$ok ) {
			diag "$test->{code} ($test->{desc})\n";
			diag explain $tokens;
			diag explain $test->{expected};
		}
	}
}

SINGLE_NUMBER_VSTRING_AS_WORD: {
	# Since perl 5.8.1, a v-string without a dot is a string before => and
	# as a hash subscript, like any other bareword there.
  TODO: {
		local $TODO =
		  "v1 before => or in a subscript is read as a version (GH#482)";
		v_tokens_are 'my %h = ( v1 => 1 ); print $h{v1};', "Word", "Word";

		v_tokens_are 'v1=>1',        "Word";
		v_tokens_are '$h{ v1 }',     "Word";
		v_tokens_are '$h{v1}{v2}',   "Word", "Word";
		v_tokens_are '$r->{v5}',     "Word";
		v_tokens_are '@h{v1}',       "Word";
		v_tokens_are '$_{v1}',       "Word";
		v_tokens_are '$h{a}[0]{v1}', "Word";
		v_tokens_are '$x = $$r{v1}', "Word";

		# From Type::Params
		v_tokens_are
		  'our %EXPORT_TAGS = ( v1 => [ qw( compile compile_named ) ] );',
		  "Word";
	}

	# A v-string with a dot, one before a => on the next line, and one in a
	# block or an anonymous hash stay v-strings.
	v_tokens_are 'v1.2 => 1',          "Number::Version";
	v_tokens_are '$h{v1.2}',           "Number::Version";
	v_tokens_are 'x(v1,2)',            "Number::Version";
	v_tokens_are '%h = ( v1 , 2 );',   "Number::Version";
	v_tokens_are "%h = ( v1\n=> 2 );", "Number::Version";
	v_tokens_are 'sub f { v1 }',       "Number::Version";
	v_tokens_are '@x = map { v1 } 1;', "Number::Version";
	v_tokens_are '$x = { v1 };',       "Number::Version";
}

sub get_class {
	my ( $t ) = @_;
	my $ql = $QUOTELIKE{$t};
	return "PPI::Token::$ql" if $ql;
	return 'PPI::Token::Operator' if $OPERATOR{$t};
	return 'PPI::Token::Word';
}

sub v_tokens_are {
	my ( $code, @classes ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my $document = safe_new \$code;
	my @v_tokens = grep $_->content =~ /^v\d/, $document->tokens;
	( my $name = $code ) =~ s/\n/\\n/g;
	is_deeply [ map ref, @v_tokens ], [ map "PPI::Token::$_", @classes ], $name;
	return;
}
