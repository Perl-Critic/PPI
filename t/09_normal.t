#!/usr/bin/perl

# Testing of the normalization functions.
# (only very basic at this point)

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 34 + ($ENV{AUTHOR_TESTING} ? 1 : 0);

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
	ok( PPI::Normal->register( "main::just_a_test_sub", 2, "main::registered_after_a_duplicate", 2 ),
		"can add subs after one that is already registered" );
	is $LAYER{2}[-1], "main::registered_after_a_duplicate", "and the later sub gets added";
}

DUPLICATES_KEEP_THEIR_LAYER: {
	ok( PPI::Normal->register( "main::just_a_test_sub", 1 ), "can add a sub again in another layer" );
	ok !grep( { $_ eq "main::just_a_test_sub" } @{ $LAYER{1} } ), "but it stays in its first layer";
	ok !eval { PPI::Normal->register( "main::just_a_test_sub", 3 ); 1 }, "bad layers are rejected for registered subs too";
	like $@, qr/^Bad layer provided to PPI::Normal/, "registered sub with a bad layer gets the usual error";
}

REJECTS_REFERENCES: {
	ok !eval { PPI::Normal->register( sub {1}, 2 ); 1 }, "code refs are rejected";
	like $@, qr/^Bad function name provided to PPI::Normal/, "code ref gets the usual error";
	ok !eval { PPI::Normal->register( {}, 2 ); 1 }, "hash refs are rejected";
	like $@, qr/^Bad function name provided to PPI::Normal/, "hash ref gets the usual error";
}

FUNCTION_ASSIGNING_TO_UNDERSCORE: {
	sub assigns_to_underscore { $_ = "clobbered"; 1 }
	PPI::Normal->register( "main::assigns_to_underscore", 2 );
	my $functions = PPI::Normal->new(2)->process( safe_new \'1;' )->functions;
	is $functions->[-1], "main::assigns_to_underscore", "a function assigning to \$_ keeps its name in ->functions";
}
