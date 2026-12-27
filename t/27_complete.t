#!/usr/bin/perl

# Testing for the PPI::Document ->complete method

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => (43 * 3) + ($ENV{AUTHOR_TESTING} ? 1 : 0);

use PPI ();
use Helper 'safe_new';

sub code_is;





#####################################################################
# Plain statements

code_is done => "#!/usr/bin/perl\n\nprint 1;\n", "statement with a semicolon";
code_is open => "#!/usr/bin/perl\n\nprint 1\n",  "statement without a semicolon";





#####################################################################
# Compound statements

code_is done => "if (1) { 1 }",               "if statement";
code_is done => "if (1) { 1 } else { 2 }",    "if statement with else";
code_is open => "if (1) { 1 } else",          "if statement with else and no block";
code_is open => "if (1) { 1 } elsif (2)",     "if statement with elsif and no block";
code_is open => "{ 1 ",                       "bare block with unclosed brace";
code_is open => 'for my $x (1) {',            "for loop with unclosed brace";
code_is open => "while (1) { 1 } continue {", "while loop with continue and unclosed brace";
code_is open => 'try { 1 } catch ($e) {',     "try statement with catch and unclosed brace";

code_is done => "{ 1 }",                               "bare block";
code_is done => "LABEL: { 1 } continue { 2 }",         "bare block with a label and continue block";
code_is done => 'for my $x (1) { 1 }',                 "for loop with a variable";
code_is done => 'foreach my $x (1) { 1 }',             "foreach loop with a variable";
code_is done => 'for (my $i = 0; $i < 1; $i++) { 1 }', "C-style for loop";
code_is done => "for (1) { 1 } continue { 2 }",        "for loop with continue block";
code_is done => 'print 1; for my $x (1) { 1 }',        "for loop after another statement";
code_is open => 'for my $x (1)',                       "for loop without a block";
code_is done => "while (1) { 1 }",                     "while loop";
code_is done => "until (1) { 1 }",                     "until loop";
code_is done => "LABEL: while (1) { 1 }",              "while loop with a label";
code_is done => "while (1) { 1 } continue { 2 }",      "while loop with continue block";
code_is open => "while (1)",                           "while loop without a block";
code_is open => "while (1) { 1 } continue",            "while loop with continue and no block";
code_is done => 'try { 1 } catch ($e) { 2 }',          "try statement with catch";
code_is open => "try { 1 }",                           "try statement without catch";
code_is open => 'try { 1 } catch ($e)',                "try statement with catch and no block";





#####################################################################
# Sections that end the code

code_is done => "1;\n__END__\n",        "__END__ section";
code_is open => "if (1) {\n__DATA__\n", "unclosed brace before a __DATA__ section";

code_is done => "1;\n__DATA__\n",        "empty __DATA__ section";
code_is done => "1;\n__DATA__\nfoo {\n", "__DATA__ section with content";





#####################################################################
# Declarations

code_is done => "package Foo;",  "package statement";
code_is open => "package Foo",   "package statement without semicolon";
code_is open => "package Foo {", "package block with unclosed brace";
code_is done => "sub foo { 1 }", "sub";
code_is open => "sub foo",       "sub without block or semicolon";
code_is done => "BEGIN { 1 }",   "BEGIN block";

$TODO = "complete is false for package blocks (GH#464) and forward declarations";
code_is done => "package Foo { 1 }",     "package block";
code_is done => "package Foo 1.0 { 1 }", "package block with a version";
code_is done => "sub foo;",              "forward declaration of a sub";
code_is done => 'sub foo($$);',          "forward declaration of a sub with a prototype";
code_is done => "my sub foo;",           "forward declaration of a lexical sub";
code_is done => "sub BEGIN;",            "forward declaration of a sub named BEGIN";
undef $TODO;

sub code_is {
	my ( $expected, $code, $name ) = @_;
	local $Test::Builder::Level = $Test::Builder::Level + 1;
	my $document = safe_new \$code, feature_mods => { try => 1 };

	# Turn a die into a failure of this one test
	my $got = eval { $document->complete ? "done" : "open" };
	$got = "died: $@" if $@;
	return is( $got, $expected, "$name is $expected" );
}
