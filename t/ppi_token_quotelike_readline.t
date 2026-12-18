#!/usr/bin/perl

# Tests where PPI::Token::QuoteLike::Readline starts: a <...> where perl
# expects a term is a readline or a glob, elsewhere the < is a less-than.

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 30 + ( $ENV{AUTHOR_TESTING} ? 1 : 0 );

use PPI ();
use Helper 'safe_new';

sub significant_tokens_are;

AFTER_A_TERM: {
	# A builtin that takes no operand is a whole term, so perl reads
	# `time <$x>1` as two comparisons.
	significant_tokens_are 'my $t = time <$x>1;', [    #
		Word     => 'my',   Symbol   => '$t', Operator  => '=',     #
		Word     => 'time', Operator => '<',  Symbol    => '$x',    #
		Operator => '>',    Number   => '1',  Structure => ';'      #
	];

	# A postfix ++ ends a term, so the < after it is a less-than.
	significant_tokens_are 'my $i = $j++ <$n and $m> 0;', [         #
		Word     => 'my', Symbol   => '$i',  Operator  => '=',      #
		Symbol   => '$j', Operator => '++',  Operator  => '<',      #
		Symbol   => '$n', Operator => 'and', Symbol    => '$m',     #
		Operator => '>',  Number   => '0',   Structure => ';'       #
	];
}

TODO: {
	local $TODO = 'a <...> after a builtin that takes an operand, or after'
	  . ' an operator, is read as less-than';

	# perl: unlink glob('tmp/*');
	significant_tokens_are 'unlink <tmp/*>;', [    #
		Word      => 'unlink', 'QuoteLike::Readline' => '<tmp/*>',    #
		Structure => ';'                                              #
	];

	significant_tokens_are 'print CORE::unlink <tmp/*>;', [           #
		Word                  => 'print',   Word      => 'CORE::unlink',    #
		'QuoteLike::Readline' => '<tmp/*>', Structure => ';'                #
	];

	significant_tokens_are 'sort <STDIN>;', [                               #
		Word      => 'sort', 'QuoteLike::Readline' => '<STDIN>',            #
		Structure => ';'                                                    #
	];

	# Read as less-than, the / after the > started a match that swallowed
	# the rest of the statement.
	significant_tokens_are 'my $x = $ok ? <$f> // "" : "";', [    #
		Word     => 'my', Symbol => '$x', Operator => '=', Symbol => '$ok',    #
		Operator => '?',  'QuoteLike::Readline' => '<$f>', Operator => '//',   #
		'Quote::Double' => '""', Operator => ':', 'Quote::Double'   => '""',   #
		Structure       => ';'                                                 #
	];

	significant_tokens_are 'my $x = $ok ? <$f> / 2 : 0;', [                    #
		Word     => 'my', Symbol => '$x', Operator => '=', Symbol => '$ok',    #
		Operator => '?',  'QuoteLike::Readline' => '<$f>', Operator => '/',    #
		Number   => '2',  Operator => ':', Number => '0', Structure => ';'     #
	];

	# In a glob the / inside the <...> started the match, so it ran on
	# into the next statement.
	significant_tokens_are 'my @f = sort <./nope-*-xyz>;', [    #
		Word => 'my', Symbol => '@f', Operator => '=', Word => 'sort',    #
		'QuoteLike::Readline' => '<./nope-*-xyz>', Structure => ';'       #
	];

	significant_tokens_are 'my @f = sort <./a-*>; print "y";', [          #
		Word => 'my', Symbol => '@f', Operator => '=', Word => 'sort',    #
		'QuoteLike::Readline' => '<./a-*>', Structure => ';',             #
		Word => 'print', 'Quote::Double' => '"y"', Structure => ';'       #
	];

	# With a -DIGIT in the glob, the -1 became a Number and the y/ a
	# transliteration that swallowed the next statement.
	significant_tokens_are 'my @b = sort </tmp/x-1/y/*.pl>; print 1;', [    #
		Word => 'my', Symbol => '@b', Operator => '=', Word => 'sort',        #
		'QuoteLike::Readline' => '</tmp/x-1/y/*.pl>',                         #
		Structure => ';', Word => 'print', Number => '1', Structure => ';'    #
	];
}

sub significant_tokens_are {
	my ( $code, $expected ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my $document = safe_new \$code;
	my @got      = map +( ref($_) =~ /^PPI::Token::(.+)/, $_->content ),
	  grep $_->significant, $document->tokens;
	is_deeply \@got, $expected, $code;
	return;
}
