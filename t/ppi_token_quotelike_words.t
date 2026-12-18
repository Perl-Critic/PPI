#!/usr/bin/perl

# Unit testing for PPI::Token::QuoteLike::Words

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 2445 + ($ENV{AUTHOR_TESTING} ? 1 : 0);
use B qw( perlstring );

use PPI ();
use Helper 'safe_new';

sub permute_test;
sub assemble_and_run;
sub test_statement;
sub LAST_DOC;

my $LAST_DOC;

my %known_bad = map { $_ => 1 } "qw ' \\' '", "qw ( \\( )", "qw ( \\) )", "qw / \\/ /", "qw 1 a \\1 1", "qw < \\< >", "qw < \\> >", "qw [ \\[ ]", "qw [ \\] ]", "qw \" \\\" \"", "qw a \\a a", "qw { \\{ }", "qw { \\} }", "qw# \\# #", "qw#\\##", "qw#\n\\#\n#", "qw' \\' '", "qw'\\''", "qw'\f\\'\f'", "qw'\n\\'\n'", "qw'\t\\'\t'", "qw( \\( )", "qw( \\) )", "qw( \\\\ )", "qw(\\()", "qw(\\))", "qw(\f\\(\f)", "qw(\f\\)\f)", "qw(\n\\(\n)", "qw(\n\\)\n)", "qw(\n\\\\\n)", "qw(\t\\(\t)", "qw(\t\\)\t)", "qw/ \\/ /", "qw/\\//", "qw/\f\\/\f/", "qw/\n\\/\n/", "qw/\t\\/\t/", "qw< \\< >", "qw< \\> >", "qw<\\<>", "qw<\\>>", "qw<\f\\<\f>", "qw<\f\\>\f>", "qw<\n\\<\n>", "qw<\n\\>\n>", "qw<\t\\<\t>", "qw<\t\\>\t>", "qw[ \\[ ]", "qw[ \\] ]", "qw[\\[]", "qw[\\]]", "qw[\f\\[\f]", "qw[\f\\]\f]", "qw[\n\\[\n]", "qw[\n\\]\n]", "qw[\t\\[\t]", "qw[\t\\]\t]", "qw\" \\\" \"", "qw\"\\\"\"", "qw\"\f\\\"\f\"", "qw\"\n\\\"\n\"", "qw\"\t\\\"\t\"", "qw\f'\f\\'\f'", "qw\f(\f\\(\f)", "qw\f(\f\\)\f)", "qw\f/\f\\/\f/", "qw\f<\f\\<\f>", "qw\f<\f\\>\f>", "qw\f[\f\\[\f]", "qw\f[\f\\]\f]", "qw\f\"\f\\\"\f\"", "qw\f{\f\\{\f}", "qw\f{\f\\}\f}", "qw\n'\n\\'\n'", "qw\n(\n\\(\n)", "qw\n(\n\\)\n)", "qw\n/\n\\/\n/", "qw\n<\n\\<\n>", "qw\n<\n\\>\n>", "qw\n[\n\\[\n]", "qw\n[\n\\]\n]", "qw\n\"\n\\\"\n\"", "qw\na\n\\a\na", "qw\n{\n\\{\n}", "qw\n{\n\\}\n}", "qw\t'\t\\'\t'", "qw\t(\t\\(\t)", "qw\t(\t\\)\t)", "qw\t/\t\\/\t/", "qw\t<\t\\<\t>", "qw\t<\t\\>\t>", "qw\t[\t\\[\t]", "qw\t[\t\\]\t]", "qw\t\"\t\\\"\t\"", "qw\t{\t\\{\t}", "qw\t{\t\\}\t}", "qw{ \\{ }", "qw{ \\} }", "qw{\\{}", "qw{\\}}", "qw{\f\\{\f}", "qw{\f\\}\f}", "qw{\n\\{\n}", "qw{\n\\}\n}", "qw{\t\\{\t}", "qw{\t\\}\t}";

LITERAL: {
	# empty
	permute_test [], '/', '/', [];
	permute_test [], '"', '"', [];
	permute_test [], "'", "'", [];
	permute_test [], '(', ')', [];
	permute_test [], '{', '}', [];
	permute_test [], '[', ']', [];
	permute_test [], '<', '>', [];

	# words
	permute_test ['a', 'b', 'c'],      '/', '/', ['a', 'b', 'c'];
	permute_test ['a,', 'b', 'c,'],    '/', '/', ['a,', 'b', 'c,'];
	permute_test ['a', ',', '#', 'c'], '/', '/', ['a', ',', '#', 'c'];
	permute_test ['f_oo', 'b_ar'],     '/', '/', ['f_oo', 'b_ar'];

	# it's allowed for both delims to be closers
	permute_test ['a'], ')', ')', ['a'];
	permute_test ['a'], '}', '}', ['a'];
	permute_test ['a'], ']', ']', ['a'];
	permute_test ['a'], '>', '>', ['a'];

	# containing things that sometimes are delimiters
	permute_test ['/'],        '(', ')', ['/'];
	permute_test ['//'],       '(', ')', ['//'];
	permute_test ['qw()'],     '(', ')', ['qw()'];
	permute_test ['qw', '()'], '(', ')', ['qw', '()'];
	permute_test ['qw//'],     '(', ')', ['qw//'];

	# nested delimiters
	permute_test ['()'],           '(', ')', ['()'];
	permute_test ['{}'],           '{', '}', ['{}'];
	permute_test ['[]'],           '[', ']', ['[]'];
	permute_test ['<>'],           '<', '>', ['<>'];
	permute_test ['((', ')', ')'], '(', ')', ['((', ')', ')'];
	permute_test ['{{', '}', '}'], '{', '}', ['{{', '}', '}'];
	permute_test ['[[', ']', ']'], '[', ']', ['[[', ']', ']'];
	permute_test ['<<', '>', '>'], '<', '>', ['<<', '>', '>'];

	my $bs = '\\'; # a single backslash character

	# escaped opening and closing
	permute_test ["$bs)"],   '(', ')', [')'];
	permute_test ["$bs("],   '(', ')', ['('];
	permute_test ["$bs}"],   '{', '}', ['}'];
	permute_test [$bs.'{'], '{', '}', ['{'];
	permute_test ["$bs]"],   '[', ']', [']'];
	permute_test [$bs.'['], '[', ']', ['['];
	permute_test ["$bs<"],   '<', '>', ['<'];
	permute_test ["$bs>"],   '<', '>', ['>'];
	permute_test ["$bs/"],   '/', '/', ['/'];
	permute_test ["$bs'"],   "'", "'", ["'"];
	permute_test [$bs.'"'],  '"', '"', ['"'];

	# alphanum delims have to be separated from qw
	assemble_and_run " ",  ['a', "${bs}1"], '1', " ",  " ",  '1', ['a', '1'];
	assemble_and_run " ",  ["${bs}a"],      'a', " ",  " ",  'a', ['a'];
	assemble_and_run "\n", ["${bs}a"],      'a', "\n", "\n", 'a', ['a'];

	# '#' delims cannot be separated from qw
	assemble_and_run '',  ['a'],      '#', '',   ' ',  '#', ['a'];
	assemble_and_run '',  ['a'],      '#', ' ',  ' ',  '#', ['a'];
	assemble_and_run '',  ["$bs#"],   '#', '',   ' ',  '#', ['#'];
	assemble_and_run '',  ["$bs#"],   '#', ' ',  ' ',  '#', ['#'];
	assemble_and_run '',  ["$bs#"],   '#', "\n", "\n", '#', ['#'];

	# a single backslash represents itself
	assemble_and_run '',  [$bs],  '(', ' ',  ' ', ')', [$bs];
	assemble_and_run '',  [$bs],  '(', "\n", ' ', ')', [$bs];

	# a double backslash represents itself
	assemble_and_run '',  ["$bs$bs"],  '(', ' ',  ' ', ')', [$bs];
	assemble_and_run '',  ["$bs$bs"],  '(', "\n", ' ', ')', [$bs];

	# even backslash can be a delimiter, in when it is, backslashes
	# can't be embedded or escaped.
	assemble_and_run '',   [],    $bs, ' ',  ' ',  $bs, [];
	assemble_and_run '',   [],    $bs, "\n", "\n", $bs, [];
	assemble_and_run '',   ['a'], $bs, '',   ' ',  $bs, ['a'];
	assemble_and_run ' ',  ['a'], $bs, '',   ' ',  $bs, ['a'];
	assemble_and_run "\n", ['a'], $bs, '',   ' ',  $bs, ['a'];
}

$TODO = "GH#126: the line break after a comment is the delimiter";
test_statement <<"CODE",
qw # comment
( a )
CODE
  [
	"PPI::Statement"               => "qw # comment\n( a )",
	"PPI::Token::QuoteLike::Words" => "qw # comment\n( a )",
  ],
  "comment then parens";
is_deeply [ LAST_DOC->find_first("PPI::Token::QuoteLike::Words")->literal ],
  ["a"], "literal() of comment then parens";

test_statement <<"CODE",
qw # comment
/ a /
CODE
  [
	"PPI::Statement"               => "qw # comment\n/ a /",
	"PPI::Token::QuoteLike::Words" => "qw # comment\n/ a /",
  ],
  "comment then slashes";
is_deeply [ LAST_DOC->find_first("PPI::Token::QuoteLike::Words")->literal ],
  ["a"], "literal() of comment then slashes";

test_statement <<"CODE",
qw  # comment
[ a ]
CODE
  [
	"PPI::Statement"               => "qw  # comment\n[ a ]",
	"PPI::Token::QuoteLike::Words" => "qw  # comment\n[ a ]",
  ],
  "extra space before comment";
is_deeply [ LAST_DOC->find_first("PPI::Token::QuoteLike::Words")->literal ],
  ["a"], "literal() of extra space before comment";

test_statement <<"CODE",
qw # c1
# c2
( a )
CODE
  [
	"PPI::Statement"               => "qw # c1\n# c2\n( a )",
	"PPI::Token::QuoteLike::Words" => "qw # c1\n# c2\n( a )",
  ],
  "multiple comment lines";
is_deeply [ LAST_DOC->find_first("PPI::Token::QuoteLike::Words")->literal ],
  ["a"], "literal() of multiple comment lines";

test_statement <<"CODE",
qw # comment
{ a b }
CODE
  [
	"PPI::Statement"               => "qw # comment\n{ a b }",
	"PPI::Token::QuoteLike::Words" => "qw # comment\n{ a b }",
  ],
  "comment then braces";
is_deeply [ LAST_DOC->find_first("PPI::Token::QuoteLike::Words")->literal ],
  [ "a", "b" ], "literal() of comment then braces";
undef $TODO;

sub execute_test {
	my ( $code, $expected, $msg ) = @_;

	my $d = safe_new \$code;
	my $found = $d->find( 'PPI::Token::QuoteLike::Words' ) || [];
	is( @$found, 1, "$msg - exactly one qw" );
	is( $found->[0]->content, $code, "$msg content()" );
	is_deeply( [ $found->[0]->literal ], $expected, "literal()"  ); # can't dump $msg, as it breaks TODO parsing

	return;
}

sub assemble_and_run {
	my ( $pre_left_delim, $words_in, $left_delim, $delim_padding, $word_separator, $right_delim, $expected ) = @_;

	my $code = "qw$pre_left_delim$left_delim$delim_padding" . join(' ', @$words_in) . "$delim_padding$right_delim";
	execute_test $code, $expected, $code;

	return;
}

sub permute_test {
	my ( $words_in, $left_delim, $right_delim, $expected ) = @_;

	assemble_and_run "",  $words_in, $left_delim, "", " ",  $right_delim, $expected;
	assemble_and_run "",  $words_in, $left_delim, "", "\t", $right_delim, $expected;
	assemble_and_run "",  $words_in, $left_delim, "", "\n", $right_delim, $expected;
	assemble_and_run "",  $words_in, $left_delim, "", "\f", $right_delim, $expected;

	assemble_and_run "",  $words_in, $left_delim, " ", " ",   $right_delim, $expected;
	assemble_and_run "",  $words_in, $left_delim, "\t", "\t", $right_delim, $expected;
	assemble_and_run "",  $words_in, $left_delim, "\n", "\n", $right_delim, $expected;
	assemble_and_run "",  $words_in, $left_delim, "\f", "\f", $right_delim, $expected;

	assemble_and_run " ",  $words_in, $left_delim, " ", " ",   $right_delim, $expected;
	assemble_and_run "\t", $words_in, $left_delim, "\t", "\t", $right_delim, $expected;
	assemble_and_run "\n", $words_in, $left_delim, "\n", "\n", $right_delim, $expected;
	assemble_and_run "\f", $words_in, $left_delim, "\f", "\f", $right_delim, $expected;

	return;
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
