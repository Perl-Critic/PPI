# Tests that DepReqs->prepare_shard, which lists the dists and prereqs of a
# shard of the "test dependent modules" workflow, only goes on with a CPAN
# index that has loaded, and adds the prereqs that a dist needs but doesn't
# declare. CPAN is faked, so this needs neither network nor time.
use Test2::V0;
use strictures 2;
use experimental qw( signatures postderef );

use Capture::Tiny 'capture_merged';
use Cwd 'getcwd';
use File::Temp 'tempdir';
use IO::All;
use Test::DependentModules ();

my ( $RELOADS, @WAITS );

BEGIN { *CORE::GLOBAL::sleep = \&record_wait }
use lib "xt";
use DepReqs;

run();

sub run {
	my $start_dir = getcwd;
	my $dir       = tempdir( CLEANUP => 1 );
	die "could not enter $dir: $!" unless    #
	  chdir $dir;

	my $cpanfile = qq[requires "Foo::Prereq";\nrequires "PPI";\n];
	is prepare_shard_with_index_loaded_after(0),
	  { error => "", reloads => 0, waits => [], cpanfile => $cpanfile },
	  "an index that has loaded is used as it is";
	is prepare_shard_with_index_loaded_after(2),
	  { error => "", reloads => 2, waits => [ 2, 4 ], cpanfile => $cpanfile },
	  "an empty index is reloaded until it has PPI";
	is prepare_shard_with_index_loaded_after(100),
	  {
		error    => match qr/^the CPAN index still has no PPI after 8 tries$/m,
		reloads  => 7,
		waits    => [ 2, 4, 8, 16, 32, 64, 128 ],
		cpanfile => undef,
	  },
	  "an index that stays empty stops the shard before it lists prereqs";

	my %undeclared = ( "Foo-Dist" => ["Foo::Undeclared"], "Bar-Dist" => ["Bar::Undeclared"] );
	my $todo       = todo "shards only install declared prereqs";
	is prepare_shard_with_index_loaded_after( 0, %undeclared )->{cpanfile},
	  qq[requires "Foo::Prereq";\nrequires "Foo::Undeclared";\nrequires "PPI";\n],
	  "a shard installs the undeclared prereqs of its own dists";
	undef $todo;

	die "could not return to $start_dir: $!" unless    #
	  chdir $start_dir;
	done_testing;
	return;
}

# Returns what prepare_shard does for a shard of one dist, when the CPAN index
# only knows distributions after the given number of reloads, and dists need the
# given modules without declaring them
sub prepare_shard_with_index_loaded_after ( $reloads_needed, %undeclared ) {
	( $RELOADS, @WAITS ) = (0);
	io("xt/dependents")->assert->print("Foo-Dist\n");
	io("xt/cpanfile")->unlink if -e "xt/cpanfile";
	no warnings qw( redefine once );
	local *Test::DependentModules::_load_cpan = sub { };
	local *CPAN::Index::reload                = sub { $RELOADS++ };
	local *DepReqs::cpan_distribution =
	  sub ( $class, $dist ) { $RELOADS >= $reloads_needed };
	local *DepReqs::prereqs            = sub ( $class, $dist ) { "Foo::Prereq" };
	local *DepReqs::undeclared_prereqs = sub ($class) { %undeclared };
	local *DepReqs::has_known_author   = sub ( $class, $dist ) { 1 };
	local *DepReqs::ppi_prereqs        = sub ($class) { };
	my $error = "";
	capture_merged {
		$error = $@ unless    #
		  eval { DepReqs->prepare_shard( 0, 1 ); 1 };
	};
	return {
		error    => $error,
		reloads  => $RELOADS,
		waits    => [@WAITS],
		cpanfile => -e "xt/cpanfile" ? io("xt/cpanfile")->all : undef,
	};
}

sub record_wait ($seconds) { push @WAITS, $seconds }
