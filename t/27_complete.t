#!/usr/bin/perl

# Testing for the PPI::Document ->complete method

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More; # Plan comes later

use File::Spec::Functions qw( catdir );
use PPI ();
use PPI::Test qw( find_files );
use Helper 'safe_new';

sub code_is;

# This test uses a series of ordered files, containing test code.
# The letter after the number acts as a boolean yes/no answer to
# "Is this code complete"
my @files = find_files( catdir( 't', 'data', '27_complete' ) );
my $tests = (scalar(@files) * 3) + 1 + (25 * 3) + ($ENV{AUTHOR_TESTING} ? 1 : 0);
plan( tests => $tests );





#####################################################################
# Resource Location

ok( scalar(@files), 'Found at least one ->complete test file' );
foreach my $file ( @files ) {
	# Load the document
	my $document = safe_new $file;

	# Test if complete or not
	my $got      = !! ($document->complete);
	my $expected = !! ($file =~ /\d+y\w+\.code$/);
	my $isnot    = ($got == $expected) ? 'is' : 'is NOT';
	is( $got, $expected, "File $file $isnot complete" );
}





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

$TODO = "complete dies for compound statements other than if (GH#477)";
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
