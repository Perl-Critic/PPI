#!/usr/bin/perl

# Testing of the normalization functions.
# (only very basic at this point)

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 32 + ($ENV{AUTHOR_TESTING} ? 1 : 0);

use PPI ();
use PPI::Singletons qw( %LAYER );
use Helper 'safe_new';





#####################################################################
# Creation and Manipulation

SCOPE: {
	my $Document = safe_new \'my $foo = bar();';

	my $Normal = $Document->normalized;
	isa_ok( $Normal, 'PPI::Document::Normalized' );
	is( $Normal->version, $PPI::Normal::VERSION, '->version matches $VERSION' );
	my $functions = $Normal->functions;
	is( ref $functions, 'ARRAY', '->functions returns an array ref' );
	ok( scalar(@$functions), '->functions returns at least 1 function' );
}



#####################################################################
# Basic Empiric Tests

# Basic empiric testing
SCOPE: {
	# The following should be equivalent
	my $Document1 = safe_new \'my $foo = 1; # comment';
	my $Document2 = safe_new \'my  $foo=1 ;# different comment';
	my $Document3 = safe_new \'sub foo { print "Hello World!\n"; }';
	my $Normal1 = $Document1->normalized;
	my $Normal2 = $Document2->normalized;
	my $Normal3 = $Document3->normalized;
	isa_ok( $Normal1, 'PPI::Document::Normalized' );
	isa_ok( $Normal2, 'PPI::Document::Normalized' );
	isa_ok( $Normal3, 'PPI::Document::Normalized' );
	is( $Normal1->equal( $Normal2 ), 1, '->equal returns true for equivalent code' );
	is( $Normal1->equal( $Normal3 ), '', '->equal returns false for different code' );
}

NO_DOUBLE_REG: {
	sub just_a_test_sub { "meep" }
	ok( PPI::Normal->register( "main::just_a_test_sub", 2 ), "can add subs" );
	is $LAYER{2}[-1], "main::just_a_test_sub", "and find subs at right layer";
	my $size = @{ $LAYER{2} };
	ok( PPI::Normal->register( "main::just_a_test_sub", 2 ), "can add subs again" );
	is scalar @{ $LAYER{2} }, $size, "but sub isn't added twice";
}

REGISTERS_PAST_A_DUPLICATE: {
	sub registered_after_a_duplicate { 1 }
	ok +PPI::Normal->register(
		"main::just_a_test_sub", 2, "main::registered_after_a_duplicate", 2
	  ),
	  "can add subs after one that is already registered";
  TODO: {
		local $TODO =
		  "register stops at the first sub that is already registered";
		is $LAYER{2}[-1], "main::registered_after_a_duplicate",
		  "and the later sub gets added";
	}
}

DUPLICATES_KEEP_THEIR_LAYER: {
	ok +PPI::Normal->register( "main::just_a_test_sub", 1 ),
	  "registering a sub again with another layer succeeds";
	ok !grep( $_ eq "main::just_a_test_sub", @{ $LAYER{1} } ),
	  "but it stays in its first layer";
  TODO: {
		local $TODO =
		  "register returns before checking the layer of a registered sub";
		ok !eval { PPI::Normal->register( "main::just_a_test_sub", 3 ); 1 },
		  "bad layers are rejected for registered subs too";
		like $@, qr/^Bad layer provided to PPI::Normal/,
		  "registered sub with a bad layer gets the usual error";
	}
}

TWICE_IN_ONE_CALL: {
	sub registered_twice_in_one_call { 1 }
	ok +PPI::Normal->register(
		"main::registered_twice_in_one_call", 1,
		"main::registered_twice_in_one_call", 2
	  ),
	  "can add a sub twice in one call";
	is $LAYER{1}[-1], "main::registered_twice_in_one_call",
	  "and it goes into the first layer given";
	ok !grep( $_ eq "main::registered_twice_in_one_call", @{ $LAYER{2} } ),
	  "but not into the second";
}

MISSING_LAYER: {
	sub registered_without_a_layer { 1 }
	ok !eval { PPI::Normal->register("main::registered_without_a_layer"); 1 },
	  "subs without a layer are rejected";
	like $@, qr/^Bad layer provided to PPI::Normal/,
	  "sub without a layer gets the bad layer error";
}
