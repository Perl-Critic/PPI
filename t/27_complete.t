#!/usr/bin/perl

# Testing for the PPI::Document ->complete method

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More; # Plan comes later

use File::Spec::Functions qw( catdir );
use PPI ();
use PPI::Test qw( find_files );
use Helper 'safe_new';

# This test uses a series of ordered files, containing test code.
# The letter after the number acts as a boolean yes/no answer to
# "Is this code complete"
my @files = find_files( catdir( 't', 'data', '27_complete' ) );

# Code that has to be complete or incomplete, as [ $code, $expected, $name ]
my @compound = (
	[ '{ 1 }',                                 1, 'bare block' ],
	[ '{ 1 ',                                  0, 'bare block with unclosed brace' ],
	[ 'for my $x (1) { 1 }',                   1, 'for loop with a variable' ],
	[ 'foreach my $x (1) { 1 }',               1, 'foreach loop with a variable' ],
	[ 'for (my $i = 0; $i < 1; $i++) { 1 }',   1, 'C-style for loop' ],
	[ 'for my $x (1)',                         0, 'for loop without a block' ],
	[ 'for my $x (1) {',                       0, 'for loop with unclosed brace' ],
	[ 'while (1) { 1 }',                       1, 'while loop' ],
	[ 'until (1) { 1 }',                       1, 'until loop' ],
	[ 'LABEL: while (1) { 1 }',                1, 'while loop with a label' ],
	[ 'while (1)',                             0, 'while loop without a block' ],
	[ 'while (1) { 1 } continue { 2 }',        1, 'while loop with continue block' ],
	[ 'while (1) { 1 } continue',              0, 'while loop with continue and no block' ],
	[ 'while (1) { 1 } continue {',            0, 'while loop with continue and unclosed brace' ],
	[ 'print 1; for my $x (1) { 1 }',          1, 'for loop after another statement' ],
	[ 'if (1) { 1 }',                          1, 'if statement' ],
	[ 'if (1) { 1 } else { 2 }',               1, 'if statement with else' ],
	[ 'if (1) { 1 } else',                     0, 'if statement with else and no block' ],
	[ 'if (1) { 1 } elsif (2)',                0, 'if statement with elsif and no block' ],
	[ q|use feature 'try'; try { 1 } catch ($e) { 2 }|,  1, 'try statement with catch' ],
	[ q|use feature 'try'; try { 1 }|,                   0, 'try statement without catch' ],
	[ q|use feature 'try'; try { 1 } catch ($e)|,        0, 'try statement with catch and no block' ],
	[ q|use feature 'try'; try { 1 } catch ($e) {|,      0, 'try statement with catch and unclosed brace' ],
);
my $tests = (scalar(@files) * 3) + 1 + (scalar(@compound) * 3) + ($ENV{AUTHOR_TESTING} ? 1 : 0);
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

foreach my $case ( @compound ) {
	my ( $code, $expected, $name ) = @$case;
	my $document = safe_new \$code;

	# complete used to die for any compound statement but an if
	my $got = eval { !! $document->complete };
	$got = "died: $@" if $@;

	local $TODO = "complete dies for compound statements other than if (GH#477)"
		if $got =~ /^died: /;
	is( $got, !! $expected, "$name is " . ( $expected ? 'complete' : 'incomplete' ) );
}
