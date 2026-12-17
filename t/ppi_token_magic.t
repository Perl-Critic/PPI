#!/usr/bin/perl

# Unit testing for PPI::Token::Magic

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 111 + ($ENV{AUTHOR_TESTING} ? 1 : 0);

use PPI ();
use Helper 'safe_new';

sub tokens_are;
sub symbol_names_are;


__TOKENIZER_ON_CHAR: {
	my $document = safe_new \<<'END_PERL';
$[;                     # Magic  $[
$$;                     # Magic  $$
%-;                     # Magic  %-
$#-;                    # Magic  $#-
$$foo;                  # Symbol $foo   Dereference of $foo
$^W;                    # Magic  $^W
$^WIDE_SYSTEM_CALLS;    # Magic  $^W    followed by a bareword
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

CARET_VARIABLES: {
	tokens_are "\$^W",            [ Magic => "\$^W" ];
	tokens_are "\$^Q",            [ Magic => "\$^Q" ];
	tokens_are "%^H",             [ Magic => "%^H" ];
	tokens_are "\$^WARNING_BITS", [ Magic => "\$^W", Word => "ARNING_BITS" ];
	tokens_are "\@^CAPTURE",      [ Magic => "\@^C", Word => "APTURE" ];
	tokens_are "%^CAPTURE",       [ Magic => "%^C",  Word => "APTURE" ];
	tokens_are "\@^W",            [ Magic => "\@^W" ];
	tokens_are "%^W",             [ Magic => "%^W" ];
	tokens_are "\$^a",            [ Magic => "\$^",  Word   => "a" ];
	tokens_are "\$^W1",           [ Magic => "\$^W", Number => "1" ];
}

BRACED_PUNCTUATION_VARIABLES: {
	tokens_are '${$x}',
	  [ Cast => '$', Structure => '{', Symbol => '$x', Structure => '}' ];
	symbol_names_are '${^MATCH}', [ '${^MATCH}', '${^MATCH}' ];

  TODO: {
		local $TODO =
		  "GH#452: braces around a punctuation name are that variable";
		tokens_are '${$}',   [ Magic => '${$}' ];
		tokens_are '${ $ }', [ Magic => '${ $ }' ];
		tokens_are '${!}',   [ Magic => '${!}' ];
		tokens_are '@{+}',   [ Magic => '@{+}' ];
		tokens_are '%{-}',   [ Magic => '%{-}' ];
		tokens_are '${$}[0]', [    #
			Magic  => '${$}', Structure => '[',    #
			Number => '0',    Structure => ']'     #
		];
		tokens_are 'my $var = ${$} . ".txt";', [    #
			Word            => 'my',     Whitespace => ' ',    #
			Symbol          => '$var',   Whitespace => ' ',    #
			Operator        => '=',      Whitespace => ' ',    #
			Magic           => '${$}',   Whitespace => ' ',    #
			Operator        => '.',      Whitespace => ' ',    #
			'Quote::Double' => '".txt"', Structure  => ';'     #
		];
	}

  TODO: {
		local $TODO =
		  "GH#452: the name of a braced punctuation variable has no braces";
		symbol_names_are '${$}',    [ '$$', '$$' ];
		symbol_names_are '${ $ }',  [ '$$', '$$' ];
		symbol_names_are '@{+}',    [ '@+', '@+' ];
		symbol_names_are '%{-}',    [ '%-', '%-' ];
		symbol_names_are '${$}[0]', [ '$$', '@$' ];
	}
}

sub tokens_are {
	my ( $code, $expected ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my $document = safe_new \$code;
	my @got =
	  map +( ref($_) =~ /^PPI::Token::(.+)/, $_->content ), $document->tokens;
	is_deeply \@got, $expected, $code;
	return;
}

sub symbol_names_are {
	my ( $code, $expected ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my $document = safe_new \$code;
	my $magic    = $document->find_first('PPI::Token::Magic');
	is_deeply [ $magic ? ( $magic->canonical, $magic->symbol ) : () ],
	  $expected, "canonical and symbol of $code";
	return;
}
