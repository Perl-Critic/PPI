#!/usr/bin/perl

# Unit testing for PPI::Token::Magic

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 42 + ($ENV{AUTHOR_TESTING} ? 1 : 0);

use PPI ();
use PPI::Test::Tree qw( test_statement );
use Helper 'safe_new';


__TOKENIZER_ON_CHAR: {
	my $document = safe_new \<<'END_PERL';
$[;                     # Magic  $[
$$;                     # Magic  $$
%-;                     # Magic  %-
$#-;                    # Magic  $#-
$$foo;                  # Symbol $foo   Dereference of $foo
$^W;                    # Magic  $^W
$^WIDE_SYSTEM_CALLS;    # Magic  $^WIDE_SYSTEM_CALLS
${^MATCH};              # Magic  ${^MATCH}
@{^_Bar};               # Magic  @{^_Bar}
${^_Bar}[0];            # Magic  @{^_Bar}
%{^_Baz};               # Magic  %{^_Baz}
${^_Baz}{burfle};       # Magic  %{^_Baz}
$${^MATCH};             # Magic  ${^MATCH}  Dereference of ${^MATCH}
\${^MATCH};             # Magic  ${^MATCH}
$0;                     # Magic  $0  -- program being executed
$0x2;                   # Magic  $0  -- program being executed
$10;                    # Magic  $10 -- capture variable
$1100;                  # Magic  $1100 -- capture variable
END_PERL

	$document->index_locations();

	my $symbols = $document->find( 'PPI::Token::Symbol' );

	is( scalar(@$symbols), 18, 'Found the correct number of symbols' );
	my $comments = $document->find( 'PPI::Token::Comment' );

	foreach my $token ( @$symbols ) {
		my ($hash, $class, $name, $remk) =
			split /\s+/, $comments->[$token->line_number - 1], 4;
		isa_ok( $token, "PPI::Token::$class" );
		is( $token->symbol, $name, $remk || "The symbol is $name" );
	}
}

PUNCTUATION_ARRAY: {
	# Every punctuation variable name is an array name too: perl -e
	# '@? = (1,2); print scalar(@?)' prints 2.
	test_statement '@? = (1,2);', q{
		Token::Magic               @?
		Token::Operator                =
		Structure::List
		    Token::Structure           (
		    Statement::Expression
		        Token::Number              1
		        Token::Operator            ,
		        Token::Number              2
		    Token::Structure           )
		Token::Structure               ;
	};
}

TRIPLE_DOLLAR: {
	TODO: {
		local $TODO = '$$$a is lexed as the magic $$ and $a';
		test_statement 'my $x = $$$a;', q{
			Statement::Variable
			    Token::Word           my
			    Token::Symbol             $x
			    Token::Operator           =
			    Token::Cast               $
			    Token::Cast               $
			    Token::Symbol             $a
			    Token::Structure          ;
		};
		test_statement 'my $y = $$$$b;', q{
			Statement::Variable
			    Token::Word           my
			    Token::Symbol             $y
			    Token::Operator           =
			    Token::Cast               $
			    Token::Cast               $
			    Token::Cast               $
			    Token::Symbol             $b
			    Token::Structure          ;
		};
	}
}
