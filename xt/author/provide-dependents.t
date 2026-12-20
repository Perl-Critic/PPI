# Tests DepReqs->provide_dependents, with which a run of the "test dependent
# modules" workflow either makes a new list of dependents or reuses the list of
# an earlier run.
use Test2::V0;
use strictures 2;
use experimental qw( signatures postderef );

use Cwd 'getcwd';
use File::Temp 'tempdir';
use IO::All;
use Time::Piece;
use Time::Seconds 'ONE_DAY';
use lib "xt";
use DepReqs;

run();

sub run {
	my $start_dir = getcwd;
	my $dir       = tempdir( CLEANUP => 1 );
	die "could not enter $dir: $!" unless    #
	  chdir $dir;

	is list_of_run( "workflow_dispatch", 6, 10 ), "reused",
	  "a run started by hand reuses a list from the last week";
	is list_of_run( "workflow_dispatch", 8, 10 ), "new",
	  "a run started by hand makes a new list when the last is older";
	is list_of_run( "workflow_dispatch", 6, 2 ), "new",
	  "a run with fewer levels of dependents makes a new list";
	is list_of_run( "workflow_dispatch", 6 ), "reused",
	  "a run that gives no levels of dependents tests the default ones";
	is list_of_run( "schedule", 6 ), "new",
	  "a scheduled run makes a new list, for the week's other runs to reuse";
	my $todo = todo "a run started by hand can't ask for a new list";
	is do { local $ENV{NEW_LIST} = 1; list_of_run( "workflow_dispatch", 6 ) },
	  "new", "a run started by hand makes a new list when asked to";
	undef $todo;

	die "could not return to $start_dir: $!" unless    #
	  chdir $start_dir;
	done_testing;
	return;
}

# Returns whether a run started by $event, which finds an earlier list of the
# given age, tests with that list or a new one
sub list_of_run ( $event, $days_since_list, @max_level ) {
	my $created = gmtime( time - $days_since_list * ONE_DAY );
	my $list    = { created_at => $created->strftime("%Y-%m-%dT%H:%M:%SZ") };
	no warnings 'redefine';
	local *DepReqs::newest_earlier_list = sub ( $class, $name ) { $list };
	local *DepReqs::reuse_list = sub ( $class, @ ) { write_list("reused") };
	local *DepReqs::write_dependents =
	  sub ( $class, $levels ) { write_list("new") };
	local $GitHub::Actions::github{EVENT_NAME} = $event;
	DepReqs->provide_dependents(@max_level);
	return io("xt/dependents")->all;
}

sub write_list ($content) { io("xt/dependents")->assert->print($content) }
