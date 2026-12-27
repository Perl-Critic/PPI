#!/usr/bin/perl

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More;
BEGIN {
	if ($] < 5.008007) {
		Test::More->import( skip_all => "Unicode support requires perl 5.8.7" );
		exit(0);
	}
	plan( tests => 2 + ($ENV{AUTHOR_TESTING} ? 1 : 0) );
}

use PPI ();
use PPI::Document ();

use Helper 'test_document';

#use DB::Skip subs => [
#	qw( PPI::Document::new  PPI::Lexer::lex_source  PPI::Lexer::new
#	  PPI::Lexer::_clear  PPI::Lexer::(eval)  PPI::Lexer::X_TOKENIZER
#	  PPI::Tokenizer::new  PPI::Lexer::lex_tokenizer  PPI::Node::new  ),
#	qr/^PPI::Tokenizer::__ANON__.*237.*$/
#];
#
USE_UTF8: {
	my $doc = <<'END_PERL';
use utf8; my $hash = { réd => 1 };
$hash->{ blü } = 2;
no utf8; $hash->{'örange'} = 3;
$hash->{'örange'} = 4;
$hash->{'größ'} = 999;
END_PERL
	use utf8;  # perl version check above says this is okay
	my @parse = (
		'PPI::Statement::Include',	'use utf8;',
		'PPI::Token::Word',		'use',
		'PPI::Token::Word',		'utf8',
		'PPI::Token::Structure',	';',
		'PPI::Statement::Variable',	'my $hash = { réd => 1 };',
		'PPI::Token::Word',		'my',
		'PPI::Token::Symbol',		'$hash',
		'PPI::Token::Operator',		'=',
		'PPI::Structure::Constructor',	'{ réd => 1 }',
		'PPI::Token::Structure',	'{',
		'PPI::Statement::Expression',	'réd => 1',
		'PPI::Token::Word',		'réd',
		'PPI::Token::Operator',		'=>',
		'PPI::Token::Number',		'1',
		'PPI::Token::Structure',	'}',
		'PPI::Token::Structure',	';',
		'PPI::Statement',		'$hash->{ blü } = 2;',
		'PPI::Token::Symbol',		'$hash',
		'PPI::Token::Operator',		'->',
		'PPI::Structure::Subscript',	'{ blü }',
		'PPI::Token::Structure',	'{',
		'PPI::Statement::Expression',	'blü',
		'PPI::Token::Word',		'blü',
		'PPI::Token::Structure',	'}',
		'PPI::Token::Operator',		'=',
		'PPI::Token::Number',		'2',
		'PPI::Token::Structure',	';',
	);
	no utf8;  # perl version check above says this is okay
	push @parse,
		'PPI::Statement::Include',	'no utf8;',
		'PPI::Token::Word',		'no',
		'PPI::Token::Word',		'utf8',
		'PPI::Token::Structure',	';',
		'PPI::Statement',		'$hash->{\'örange\'} = 3;',
		'PPI::Token::Symbol',		'$hash',
		'PPI::Token::Operator',		'->',
		'PPI::Structure::Subscript',	'{\'örange\'}',
		'PPI::Token::Structure',	'{',
		'PPI::Statement::Expression',	'\'örange\'',
		'PPI::Token::Quote::Single',	'\'örange\'',
		'PPI::Token::Structure',	'}',
		'PPI::Token::Operator',		'=',
		'PPI::Token::Number',		'3',
		'PPI::Token::Structure',	';',
		'PPI::Statement',		'$hash->{\'örange\'} = 4;',
		'PPI::Token::Symbol',		'$hash',
		'PPI::Token::Operator',		'->',
		'PPI::Structure::Subscript',	'{\'örange\'}',
		'PPI::Token::Structure',	'{',
		'PPI::Statement::Expression',	'\'örange\'',
		'PPI::Token::Quote::Single',	'\'örange\'',
		'PPI::Token::Structure',	'}',
		'PPI::Token::Operator',		'=',
		'PPI::Token::Number',		'4',
		'PPI::Token::Structure',	';',
		'PPI::Statement',		'$hash->{\'größ\'} = 999;',
		'PPI::Token::Symbol',		'$hash',
		'PPI::Token::Operator',		'->',
		'PPI::Structure::Subscript',	'{\'größ\'}',
		'PPI::Token::Structure',	'{',
		'PPI::Statement::Expression',	'\'größ\'',
		'PPI::Token::Quote::Single',	'\'größ\'',
		'PPI::Token::Structure',	'}',
		'PPI::Token::Operator',		'=',
		'PPI::Token::Number',		'999',
		'PPI::Token::Structure',	';',
		;
	test_document $doc, \@parse,
	  'use utf8 decodes rest of line it is on, and rest of source';
}

LOCATION: {
	# With the implementation of 'use utf8' detection, the
	# tokenizer's {line cursor} may not represent the actual
	# position of the character in the line. Fortunately it is not
	# actually used as such -- the positions are calculated
	# independently once the entire document has been built.
	#
	# This test will fail if someone decides to try to optimize the
	# position calculation by capturing {line_cursor} at the time
	# the token is built.
	my $doc = <<'END_PERL';
use utf8; my $hash = { réd => 1 };
$hash->{ blü } = 2;
no utf8; $hash->{'örange'} = 3;
$hash->{'örange'} = 4;
$hash->{'größ'} = 999;
END_PERL
	if ( my $ppi_doc = PPI::Document->new( \$doc, filename => 'use_utf8' ) ) {
	    my @got = map { $_->location } @{ $ppi_doc->find( 'PPI::Statement' ) || [] };
	    is_deeply \@got,
	    [
		[ 1,  1,  1, 1, 'use_utf8' ],	# use utf8;
		[ 1, 11, 11, 1, 'use_utf8' ],	# my $hash = { réd => 1 }
		[ 1, 24, 24, 1, 'use_utf8' ],	# { réd => 1 }
		[ 2,  1,  1, 2, 'use_utf8' ],	# $hash->{ blü } = 2;
		[ 2, 10, 10, 2, 'use_utf8' ],	# blü
		[ 3,  1,  1, 3, 'use_utf8' ],	# no utf8;
		[ 3, 10, 10, 3, 'use_utf8' ],	# $hash->{\'örange\'} = 3;
		[ 3, 18, 18, 3, 'use_utf8' ],	# \'örange\'
		[ 4,  1,  1, 4, 'use_utf8' ],	# $hash->{\'örange\'} = 4;
		[ 4,  9,  9, 4, 'use_utf8' ],	# \'örange\'
		[ 5,  1,  1, 5, 'use_utf8' ],	# $hash->{\'größ\'} = 999;
		[ 5,  9,  9, 5, 'use_utf8' ],	# \'größ\'
	    ], 'Got expected locations';
	} else {
	}
}
