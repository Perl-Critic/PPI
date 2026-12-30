#!/usr/bin/perl

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 28 + ( $ENV{AUTHOR_TESTING} ? 1 : 0 );


use PPI ();
use Helper 'test_document';

#use DB::Skip subs => [
#	qw( PPI::Document::new  PPI::Lexer::lex_source  PPI::Lexer::new
#	  PPI::Lexer::_clear  PPI::Lexer::(eval)  PPI::Lexer::X_TOKENIZER
#	  PPI::Tokenizer::new  PPI::Lexer::lex_tokenizer  PPI::Node::new  ),
#	qr/^PPI::Tokenizer::__ANON__.*237.*$/
#];


FEATURE_TRACKING: {
	test_document
	  <<'END_PERL',
		sub meep($) {}
		use 5.035;
		sub marp($left, $right) {}
END_PERL
	  [
		'PPI::Statement::Sub',        'sub meep($) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'meep',
		'PPI::Token::Prototype',      '($)',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
		'PPI::Statement::Include',    'use 5.035;',
		'PPI::Token::Word',           'use',
		'PPI::Token::Number::Float',  '5.035',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Sub',        'sub marp($left, $right) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'marp',
		'PPI::Structure::Signature',  '($left, $right)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$left, $right',
		'PPI::Token::Symbol',         '$left',
		'PPI::Token::Operator',       ',',
		'PPI::Token::Symbol',         '$right',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}'
	  ],
	  "enabling of features";
}

DOCUMENT_FEATURES: {
	test_document
	  [ feature_mods => { signatures => 1 } ],
	  <<'END_PERL',
		sub meep($) {}
		sub marp($left, $right) {}
END_PERL
	  [
		'PPI::Statement::Sub',        'sub meep($) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'meep',
		'PPI::Structure::Signature',  '($)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$',
		'PPI::Token::Symbol',         '$',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
		'PPI::Statement::Sub',        'sub marp($left, $right) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'marp',
		'PPI::Structure::Signature',  '($left, $right)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$left, $right',
		'PPI::Token::Symbol',         '$left',
		'PPI::Token::Operator',       ',',
		'PPI::Token::Symbol',         '$right',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "document-level default features";
}

DISABLE_FEATURE: {
	test_document
	  [ feature_mods => { signatures => 1 } ],
	  <<'END_PERL',
		sub meep($) {}
		no feature ('signatures');
		sub marp($left, $right) {}
END_PERL
	  [
		'PPI::Statement::Sub',        'sub meep($) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'meep',
		'PPI::Structure::Signature',  '($)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$',
		'PPI::Token::Symbol',         '$',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
		'PPI::Statement::Include',    'no feature (\'signatures\');',
		'PPI::Token::Word',           'no',
		'PPI::Token::Word',           'feature',
		'PPI::Structure::List',       '(\'signatures\')',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '\'signatures\'',
		'PPI::Token::Quote::Single',  '\'signatures\'',
		'PPI::Token::Structure',      ')',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Sub',        'sub marp($left, $right) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'marp',
		'PPI::Token::Prototype',      '($left, $right)',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "disabling of features";
}

PROTOTYPE_ATTR: {
	test_document
	  <<'END_PERL',
		sub meep :prototype($) {}
END_PERL
	  [
		'PPI::Statement::Sub'   => 'sub meep :prototype($) {}',
		'PPI::Token::Word'      => 'sub',
		'PPI::Token::Word'      => 'meep',
		'PPI::Token::Operator'  => ':',
		'PPI::Token::Attribute' => 'prototype($)',
		'PPI::Structure::Block' => '{}',
		'PPI::Token::Structure' => '{',
		'PPI::Token::Structure' => '}',
	  ],
	  "prototype attribute";
}

SYNTAX_KEYWORD_TRY: {
	test_document
	  <<'END_PERL',
		use Syntax::Keyword::Try;
		try{}catch{}
END_PERL
	  [
		'PPI::Statement::Include'  => 'use Syntax::Keyword::Try;',
		'PPI::Token::Word'         => 'use',
		'PPI::Token::Word'         => 'Syntax::Keyword::Try',
		'PPI::Token::Structure'    => ';',
		'PPI::Statement::Compound' => 'try{}catch{}',
		'PPI::Token::Word'         => 'try',
		'PPI::Structure::Block'    => '{}',
		'PPI::Token::Structure'    => '{',
		'PPI::Token::Structure'    => '}',
		'PPI::Token::Word'         => 'catch',
		'PPI::Structure::Block'    => '{}',
		'PPI::Token::Structure'    => '{',
		'PPI::Token::Structure'    => '}',
	  ],
	  "Syntax::Keyword::Try";
}

CORE_TRY: {
	test_document
	  <<'END_PERL',
		use feature "try";
		try{}catch($e){}
END_PERL
	  [
		'PPI::Statement::Include',    'use feature "try";',
		'PPI::Token::Word',           'use',
		'PPI::Token::Word',           'feature',
		'PPI::Token::Quote::Double',  '"try"',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Compound',   'try{}catch($e){}',
		'PPI::Token::Word',           'try',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
		'PPI::Token::Word',           'catch',
		'PPI::Structure::List',       '($e)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$e',
		'PPI::Token::Symbol',         '$e',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "core try";
}

FINALLY: {
	my @block = (
		'PPI::Structure::Block' => '{}',
		'PPI::Token::Structure' => '{',
		'PPI::Token::Structure' => '}',
	);
	my @next_statement = (
		'PPI::Statement'        => '1;',
		'PPI::Token::Number'    => '1',
		'PPI::Token::Structure' => ';',
	);

	test_document [ feature_mods => { try => "perl" } ],
	  'try {} catch ($e) {} finally {} 1;',
	  [
		'PPI::Statement::Compound' => 'try {} catch ($e) {} finally {}',
		'PPI::Token::Word'         => 'try',
		@block,
		'PPI::Token::Word'           => 'catch',
		'PPI::Structure::List'       => '($e)',
		'PPI::Token::Structure'      => '(',
		'PPI::Statement::Expression' => '$e',
		'PPI::Token::Symbol'         => '$e',
		'PPI::Token::Structure'      => ')',
		@block,
		'PPI::Token::Word' => 'finally',
		@block,
		@next_statement,
	  ],
	  "core try with catch and finally";
	test_document [ feature_mods => { try => "Syntax::Keyword::Try" } ],
	  'try {} catch {} finally {} 1;',
	  [
		'PPI::Statement::Compound' => 'try {} catch {} finally {}',
		'PPI::Token::Word'         => 'try',
		@block,
		'PPI::Token::Word' => 'catch',
		@block,
		'PPI::Token::Word' => 'finally',
		@block,
		@next_statement,
	  ],
	  "Syntax::Keyword::Try with catch and finally";
	test_document [ feature_mods => { try => "Syntax::Keyword::Try" } ],
	  'try {} finally {} 1;',
	  [
		'PPI::Statement::Compound' => 'try {} finally {}',
		'PPI::Token::Word'         => 'try',
		@block,
		'PPI::Token::Word' => 'finally',
		@block,
		@next_statement,
	  ],
	  "Syntax::Keyword::Try with finally and no catch";
}

HOMEBREW_ARGS: {
	test_document
	  [ custom_feature_includes => { MyStrict => { signatures => 1 } } ],
	  <<'END_PERL',
		use MyStrict;
		sub meep($) {}
		sub marp($left, $right) {}
END_PERL
	  [
		'PPI::Statement::Include',    'use MyStrict;',
		'PPI::Token::Word',           'use',
		'PPI::Token::Word',           'MyStrict',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Sub',        'sub meep($) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'meep',
		'PPI::Structure::Signature',  '($)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$',
		'PPI::Token::Symbol',         '$',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
		'PPI::Statement::Sub',        'sub marp($left, $right) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'marp',
		'PPI::Structure::Signature',  '($left, $right)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$left, $right',
		'PPI::Token::Symbol',         '$left',
		'PPI::Token::Operator',       ',',
		'PPI::Token::Symbol',         '$right',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "simple custom boilerplate modules";
}

ENV_HOMEBREW_ARGS: {
	local $ENV{PPI_CUSTOM_FEATURE_INCLUDES} = "MyStrict: {signatures: perl}";
	test_document
	  <<'END_PERL',
		use MyStrict;
		sub meep($) {}
		sub marp($left, $right) {}
END_PERL
	  [
		'PPI::Statement::Include',    'use MyStrict;',
		'PPI::Token::Word',           'use',
		'PPI::Token::Word',           'MyStrict',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Sub',        'sub meep($) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'meep',
		'PPI::Structure::Signature',  '($)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$',
		'PPI::Token::Symbol',         '$',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
		'PPI::Statement::Sub',        'sub marp($left, $right) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'marp',
		'PPI::Structure::Signature',  '($left, $right)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$left, $right',
		'PPI::Token::Symbol',         '$left',
		'PPI::Token::Operator',       ',',
		'PPI::Token::Symbol',         '$right',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "simple custom boilerplate modules";
}

HOMEBREW_CB: {
	test_document    #
	  [
		custom_feature_include_cb => sub {
			my ($inc) = @_;
			my ($arg) = $inc->arguments;
			return ( $inc->module eq "MyStrict" and $arg->string eq "sigg" )
			  ? { signatures => 1 }
			  : ();
		}
	  ],
	  <<'END_PERL',
		use MyStrict "sigg";
		sub meep($) {}
		sub marp($left, $right) {}
END_PERL
	  [
		'PPI::Statement::Include',    'use MyStrict "sigg";',
		'PPI::Token::Word',           'use',
		'PPI::Token::Word',           'MyStrict',
		'PPI::Token::Quote::Double',  '"sigg"',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Sub',        'sub meep($) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'meep',
		'PPI::Structure::Signature',  '($)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$',
		'PPI::Token::Symbol',         '$',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
		'PPI::Statement::Sub',        'sub marp($left, $right) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'marp',
		'PPI::Structure::Signature',  '($left, $right)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$left, $right',
		'PPI::Token::Symbol',         '$left',
		'PPI::Token::Operator',       ',',
		'PPI::Token::Symbol',         '$right',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "callback for complex custom boilerplate modules";
}

CPAN_MOJOLICIOUS_LITE: {
	test_document
	  <<'END_PERL',
		use Mojolicious::Lite -signatures;
		sub meep($) {}
END_PERL
	  [
		'PPI::Statement::Include',    'use Mojolicious::Lite -signatures;',
		'PPI::Token::Word',           'use',
		'PPI::Token::Word',           'Mojolicious::Lite',
		'PPI::Token::Word',           '-signatures',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Sub',        'sub meep($) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'meep',
		'PPI::Structure::Signature',  '($)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$',
		'PPI::Token::Symbol',         '$',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "simple custom boilerplate modules";
}

CPAN_MOJO_BASE: {
	$TODO = "misparse of signatures as prototypes after use Mojo::Base -signatures";
	test_document
	  <<'END_PERL',
		use Mojo::Base 'Mojolicious', -signatures;
		sub meep($) {}
END_PERL
	  [
		'PPI::Statement::Include',    'use Mojo::Base \'Mojolicious\', -signatures;',
		'PPI::Token::Word',           'use',
		'PPI::Token::Word',           'Mojo::Base',
		'PPI::Token::Quote::Single',  '\'Mojolicious\'',
		'PPI::Token::Operator',       ',',
		'PPI::Token::Word',           '-signatures',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Sub',        'sub meep($) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'meep',
		'PPI::Structure::Signature',  '($)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$',
		'PPI::Token::Symbol',         '$',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "Mojo::Base with -signatures";
	undef $TODO;
	test_document
	  [ feature_mods => { signatures => "perl" } ],
	  <<'END_PERL',
		use Mojo::Base -base;
		sub meep($) {}
END_PERL
	  [
		'PPI::Statement::Include',    'use Mojo::Base -base;',
		'PPI::Token::Word',           'use',
		'PPI::Token::Word',           'Mojo::Base',
		'PPI::Token::Word',           '-base',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Sub',        'sub meep($) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'meep',
		'PPI::Structure::Signature',  '($)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$',
		'PPI::Token::Symbol',         '$',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "Mojo::Base without -signatures leaves signatures enabled";
	my @warnings;
	local $SIG{__WARN__} = sub { push @warnings, @_ };
	PPI::Document->new( \'use Mojo::Base $parent;' );
	is_deeply \@warnings, [], "no warnings from a variable as parent class";
}

CPAN_MODERN_PERL: {
	test_document
	  <<'END_PERL',
		use Modern::Perl 2023;
		sub meep($) {}
END_PERL
	  [
		'PPI::Statement::Include',    'use Modern::Perl 2023;',
		'PPI::Token::Word',           'use',
		'PPI::Token::Word',           'Modern::Perl',
		'PPI::Token::Number',         '2023',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Sub',        'sub meep($) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'meep',
		'PPI::Structure::Signature',  '($)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$',
		'PPI::Token::Symbol',         '$',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "simple custom boilerplate modules";
}

CPAN_EXPERIMENTAL: {
	test_document
	  <<'END_PERL',
		use experimental qw( signatures );
		sub meep($) {}
END_PERL
	  [
		'PPI::Statement::Include',      'use experimental qw( signatures );',
		'PPI::Token::Word',             'use',
		'PPI::Token::Word',             'experimental',
		'PPI::Token::QuoteLike::Words', 'qw( signatures )',
		'PPI::Token::Structure',        ';',
		'PPI::Statement::Sub',          'sub meep($) {}',
		'PPI::Token::Word',             'sub',
		'PPI::Token::Word',             'meep',
		'PPI::Structure::Signature',    '($)',
		'PPI::Token::Structure',        '(',
		'PPI::Statement::Expression',   '$',
		'PPI::Token::Symbol',           '$',
		'PPI::Token::Structure',        ')',
		'PPI::Structure::Block',        '{}',
		'PPI::Token::Structure',        '{',
		'PPI::Token::Structure',        '}',
	  ],
	  "simple custom boilerplate modules";
}

SIMPLE_LIST: {
	test_document
	  'use feature "signatures", "postderef"; 1;',
	  [
		'PPI::Statement::Include',      'use feature "signatures", "postderef";',
		'PPI::Token::Word',             'use',
		'PPI::Token::Word',             'feature',
		'PPI::Token::Quote::Double', 	'"signatures"',
		'PPI::Token::Operator',         ',',
		'PPI::Token::Quote::Double', 	'"postderef"',
		'PPI::Token::Structure',        ';',
		'PPI::Statement',             '1;',
		'PPI::Token::Number',             '1',
		'PPI::Token::Structure',    ';',
	  ],
	  "simple custom boilerplate modules";
}

SAME_LINE_FEATURE: {
	test_document
	  'use feature "signatures"; sub foo ($x) {}',
	  [
		'PPI::Statement::Include',    'use feature "signatures";',
		'PPI::Token::Word',           'use',
		'PPI::Token::Word',           'feature',
		'PPI::Token::Quote::Double',  '"signatures"',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Sub',        'sub foo ($x) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'foo',
		'PPI::Structure::Signature',  '($x)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$x',
		'PPI::Token::Symbol',         '$x',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "use feature enables signatures for the rest of its line";
	test_document
	  'use v5.36; sub foo ($x) {}',
	  [
		'PPI::Statement::Include',     'use v5.36;',
		'PPI::Token::Word',            'use',
		'PPI::Token::Number::Version', 'v5.36',
		'PPI::Token::Structure',       ';',
		'PPI::Statement::Sub',         'sub foo ($x) {}',
		'PPI::Token::Word',            'sub',
		'PPI::Token::Word',            'foo',
		'PPI::Structure::Signature',   '($x)',
		'PPI::Token::Structure',       '(',
		'PPI::Statement::Expression',  '$x',
		'PPI::Token::Symbol',          '$x',
		'PPI::Token::Structure',       ')',
		'PPI::Structure::Block',       '{}',
		'PPI::Token::Structure',       '{',
		'PPI::Token::Structure',       '}',
	  ],
	  "use VERSION enables signatures for the rest of its line";
	test_document
	  'use experimental "signatures"; sub foo ($x) {}',
	  [
		'PPI::Statement::Include',    'use experimental "signatures";',
		'PPI::Token::Word',           'use',
		'PPI::Token::Word',           'experimental',
		'PPI::Token::Quote::Double',  '"signatures"',
		'PPI::Token::Structure',      ';',
		'PPI::Statement::Sub',        'sub foo ($x) {}',
		'PPI::Token::Word',           'sub',
		'PPI::Token::Word',           'foo',
		'PPI::Structure::Signature',  '($x)',
		'PPI::Token::Structure',      '(',
		'PPI::Statement::Expression', '$x',
		'PPI::Token::Symbol',         '$x',
		'PPI::Token::Structure',      ')',
		'PPI::Structure::Block',      '{}',
		'PPI::Token::Structure',      '{',
		'PPI::Token::Structure',      '}',
	  ],
	  "use experimental enables signatures for the rest of its line";
	test_document
	  [ feature_mods => { signatures => 1 } ],
	  'no feature "signatures"; sub foo ($x) {}',
	  [
		'PPI::Statement::Include',   'no feature "signatures";',
		'PPI::Token::Word',          'no',
		'PPI::Token::Word',          'feature',
		'PPI::Token::Quote::Double', '"signatures"',
		'PPI::Token::Structure',     ';',
		'PPI::Statement::Sub',       'sub foo ($x) {}',
		'PPI::Token::Word',          'sub',
		'PPI::Token::Word',          'foo',
		'PPI::Token::Prototype',     '($x)',
		'PPI::Structure::Block',     '{}',
		'PPI::Token::Structure',     '{',
		'PPI::Token::Structure',     '}',
	  ],
	  "no feature disables signatures for the rest of its line";
}

PAREN_LIST_NO_WARNINGS: {
	my @warnings;
	local $SIG{__WARN__} = sub { push @warnings, @_ };
	PPI::Document->new( \'use feature ("signatures", "try");' );
	is_deeply \@warnings, [], "no warnings from a parenthesized feature list";
}

PLAIN_AND_PAREN_ARGUMENTS: {
	ok( PPI::Document->new( \'use feature "try", ("signatures");' ),
	  "plain and parenthesized feature arguments parse together" );
}

UNFINISHED_QUOTE_ARGUMENT: {
	ok( PPI::Document->new( \"use feature $_" ), "use feature $_" ) for qw( q qq );
}

ok( PPI::Tokenizer->new( \"d()" )->all_tokens, "bare tokenizer auto-vivifies document object" );
