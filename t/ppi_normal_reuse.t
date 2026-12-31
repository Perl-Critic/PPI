#!/usr/bin/perl

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 22 + ( $ENV{AUTHOR_TESTING} ? 1 : 0 );
use Scalar::Util 'refaddr';

use PPI ();
use PPI::Singletons '%LAYER';

my $normal = PPI::Normal->new(2);
my $other  = PPI::Normal->new(1);
my $source = \'my $x = 1;';
my $error;
my @calls;
my ( $inner, $independent );

sub callback {
	push @calls, 'callback';
	$inner       = $normal->process($source);
	$independent = $other->process($source);
	die $error if defined $error;
}

sub after_callback {
	push @calls, 'after';
}

{
	local $LAYER{2} = [ @{ $LAYER{2} } ];
	ok(
		PPI::Normal->register( 'main::callback', 2, 'main::after_callback', 2 ),
		'register test callbacks'
	);

	$error = "normalization failed\n";
	eval { $normal->process($source) };
	is( $@, $error, 'original string exception propagates' );
	is_deeply( \@calls, ['callback'],
		'later callback not run after exception' );
	is( $inner, undef, 'same instance is not reentrant' );
	isa_ok( $independent, 'PPI::Document::Normalized',
		'another instance remains usable' );

	$inner       = 'not called';
	$independent = undef;
	$error       = bless {}, 'Local::NormalizationError';
	@calls       = ();
	eval { $normal->process($source) };
	is( refaddr($@), refaddr($error), 'original exception object propagates' );
	is_deeply( \@calls, ['callback'],
		'later callback not run after object exception' );
	is( $inner, undef, 'same instance still not reentrant' );
	isa_ok( $independent, 'PPI::Document::Normalized',
		'another instance still usable' );

	$inner       = 'not called';
	$independent = undef;
	$error       = undef;
	@calls       = ();
	my $result = $normal->process($source);
	isa_ok( $result, 'PPI::Document::Normalized', 'reuse after exceptions' );
	is_deeply(
		\@calls,
		[ 'callback', 'after' ],
		'callbacks retain their order'
	);
	is( $inner, undef, 'successful call still guards reentrancy' );
	isa_ok( $independent, 'PPI::Document::Normalized',
		'independent instance still usable' );
	is(
		$result && $result->version,
		$PPI::Normal::VERSION,
		'result version unchanged'
	);
	is_deeply(
		$result && $result->functions,
		[ @{ $LAYER{1} }, @{ $LAYER{2} } ],
		'function list unchanged'
	);

	isa_ok( $normal->process($source),
		'PPI::Document::Normalized', 'repeated success on the same instance' );
	is( $normal->process(undef), undef, 'invalid input returns undef' );
	isa_ok( $normal->process($source),
		'PPI::Document::Normalized', 'reuse after invalid input' );
	isa_ok( $normal->process($source),
		'PPI::Document::Normalized', 'repeated reuse after invalid input' );

	# An early return from the result constructor must also release the guard.
	my $early = PPI::Normal->new(1);
	{
		no warnings 'redefine';
		local *PPI::Document::Normalized::new = sub { return undef };
		is( $early->process($source), undef,
			'result constructor early return' );
	}
	isa_ok( $early->process($source),
		'PPI::Document::Normalized', 'reuse after constructor early return' );
	isa_ok( $early->process($source),
		'PPI::Document::Normalized', 'repeated successful use' );
}
