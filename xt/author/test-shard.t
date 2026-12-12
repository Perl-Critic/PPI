# Tests DepReqs->test_shard, which the "test dependent modules" workflow uses to
# tell regressions from dependents that fail anyway. A fake prove stands in for
# testing the dependents, so this needs neither CPAN nor much time.
use Test2::V0;
use strictures 2;
use experimental qw( signatures postderef );

use Capture::Tiny 'capture_merged';
use Cwd 'getcwd';
use File::Temp 'tempdir';
use IO::All;

my ($XT);

sub test_shard_with;

run();

sub run {
	$XT = getcwd . "/xt";
	my $todo = todo "test_shard doesn't exist yet";
	test_shard_with "nothing fails",
	  { "Foo-Good" => "PASS", "Foo-Noisy" => "WARN" },
	  exit_code => 0,
	  verdicts  => [];
	test_shard_with "no dependents left to test", {},
	  exit_code => 0,
	  verdicts  => [];
	test_shard_with "a dependent that fails with the base too",
	  { "Foo-Good" => "PASS", "Foo-Broken" => "FAIL FAIL" },
	  exit_code => 0,
	  verdicts  => ["KNOWN: Foo-Broken (ppi FAIL, base FAIL)"];
	test_shard_with "a dependent that can't be installed with the base either",
	  { "Foo-Good" => "PASS", "Foo-Bare" => "UNKNOWN UNKNOWN" },
	  exit_code => 0,
	  verdicts  => ["KNOWN: Foo-Bare (ppi UNKNOWN, base UNKNOWN)"];
	test_shard_with "a dependent that fails only once",
	  { "Foo-Flaky" => "FAIL PASS WARN" },
	  exit_code => 0,
	  verdicts  => ["FLAKY: Foo-Flaky (ppi FAIL, base PASS, ppi WARN)"];
	test_shard_with
	  "a dependent that first works with the base and then doesn't",
	  { "Foo-Flaky" => "FAIL PASS FAIL FAIL" },
	  exit_code => 0,
	  verdicts  =>
	  ["FLAKY: Foo-Flaky (ppi FAIL, base PASS, ppi FAIL, base FAIL)"];
	test_shard_with "a dependent that works in the very last retest",
	  { "Foo-Flaky" => "FAIL PASS FAIL PASS FAIL PASS PASS" },
	  exit_code => 0,
	  verdicts  =>
	  [     "FLAKY: Foo-Flaky (ppi FAIL, base PASS, ppi FAIL, base PASS,"
		  . " ppi FAIL, base PASS, ppi PASS)" ];
	test_shard_with "a dependent that only ever works with the base",
	  {
		"Foo-Good"   => "PASS",
		"Foo-Broken" => "FAIL FAIL",
		"Foo-Victim" => "FAIL WARN FAIL PASS FAIL WARN FAIL",
	  },
	  exit_code => 1,
	  verdicts  => [
		"KNOWN: Foo-Broken (ppi FAIL, base FAIL)",
		"REGRESSION: Foo-Victim (ppi FAIL, base WARN, ppi FAIL, base PASS,"
		  . " ppi FAIL, base WARN, ppi FAIL)",
	  ];
	test_shard_with "a dependent whose result gets lost",
	  {
		"Foo-Good" => "PASS",
		"Foo-Lost" => "LOST PASS FAIL PASS FAIL PASS FAIL"
	  },
	  exit_code => 1,
	  verdicts  =>
	  [     "REGRESSION: Foo-Lost (ppi MISSING, base PASS, ppi FAIL, base PASS,"
		  . " ppi FAIL, base PASS, ppi FAIL)" ];
	test_shard_with "a dependent whose result a retest with the ppi loses",
	  {
		"Foo-Victim" => "FAIL PASS FAIL PASS FAIL PASS FAIL",
		"Foo-Lost"   => "FAIL PASS LOST PASS FAIL PASS FAIL",
	  },
	  exit_code => 1,
	  verdicts  => [
		"REGRESSION: Foo-Lost (ppi FAIL, base PASS, ppi MISSING, base PASS,"
		  . " ppi FAIL, base PASS, ppi FAIL)",
		"REGRESSION: Foo-Victim (ppi FAIL, base PASS, ppi FAIL, base PASS,"
		  . " ppi FAIL, base PASS, ppi FAIL)",
	  ];
	test_shard_with
	  "a dependent whose result the first retest with the base loses",
	  {
		"Foo-Good"   => "PASS",
		"Foo-Broken" => "FAIL FAIL",
		"Foo-Lost"   => "FAIL LOST FAIL PASS FAIL PASS FAIL",
	  },
	  exit_code => 1,
	  verdicts  => [
		"KNOWN: Foo-Broken (ppi FAIL, base FAIL)",
		"REGRESSION: Foo-Lost (ppi FAIL, base MISSING, ppi FAIL,"
		  . " base PASS, ppi FAIL, base PASS, ppi FAIL)",
	  ];
	test_shard_with
	  "a dependent whose result a later retest with the base loses",
	  {
		"Foo-Victim" => "FAIL PASS FAIL PASS FAIL PASS FAIL",
		"Foo-Lost"   => "FAIL PASS FAIL LOST FAIL PASS FAIL",
	  },
	  exit_code => 1,
	  verdicts  => [
		"REGRESSION: Foo-Lost (ppi FAIL, base PASS, ppi FAIL,"
		  . " base MISSING, ppi FAIL, base PASS, ppi FAIL)",
		"REGRESSION: Foo-Victim (ppi FAIL, base PASS, ppi FAIL,"
		  . " base PASS, ppi FAIL, base PASS, ppi FAIL)",
	  ];
	test_shard_with "the last suspect's result gets lost in a retest",
	  {
		"Foo-Good"   => "PASS",
		"Foo-Broken" => "FAIL FAIL",
		"Foo-Victim" => "FAIL PASS LOST PASS FAIL PASS FAIL",
	  },
	  exit_code => 1,
	  verdicts  => [
		"KNOWN: Foo-Broken (ppi FAIL, base FAIL)",
		"REGRESSION: Foo-Victim (ppi FAIL, base PASS, ppi MISSING,"
		  . " base PASS, ppi FAIL, base PASS, ppi FAIL)",
	  ];
	test_shard_with "testing with the base breaks down",
	  {
		"Foo-Good"   => "PASS",
		"Foo-Broken" => "FAIL LOST FAIL LOST FAIL LOST FAIL",
	  },
	  exit_code => 1,
	  verdicts  =>
	  [     "REGRESSION: Foo-Broken (ppi FAIL, base MISSING, ppi FAIL,"
		  . " base MISSING, ppi FAIL, base MISSING, ppi FAIL)" ];
	test_shard_with "testing with the ppi breaks down",
	  { "Foo-Good" => "LOST", "Foo-Broken" => "LOST" },
	  exit_code => T(),
	  verdicts  => undef;
	test_shard_with "the time runs out during the retests",
	  {
		"Foo-Good"   => "PASS/100",
		"Foo-Broken" => "FAIL/100 FAIL/10",
		"Foo-Hang"   => "FAIL/100 PASS/10 FAIL/100",
	  },
	  exit_code => 1,
	  verdicts  => [
		"KNOWN: Foo-Broken (ppi FAIL, base FAIL)",
		"REGRESSION: Foo-Hang (ppi FAIL, base PASS, ppi FAIL, out of time)",
	  ];
	test_shard_with "the time runs out before the retests",
	  { "Foo-Good" => "PASS/200", "Foo-Broken" => "FAIL/200" },
	  exit_code => 1,
	  verdicts  => ["REGRESSION: Foo-Broken (ppi FAIL, out of time)"];
	done_testing;
	return;
}

# $results has the statuses each dist gets one after another, first with the PPI
# under test and then in turns with the base and the PPI under test.  A status
# can say how many minutes testing the dist takes, as in FAIL/100, and testing
# several dists takes as long as the slowest of them.  Each shard has 300.
sub test_shard_with ( $name, $results, %expected ) {
	my $dir = tempdir( CLEANUP => 1 );
	io("$dir/xt/dependents")
	  ->assert->print( map "$_\n", sort keys $results->%* );
	io("$dir/results")
	  ->print( map "$_ $results->{$_}\n", sort keys $results->%* );
	io("$dir/bin/prove")->assert->print( fake_prove() );
	chmod 0755, "$dir/bin/prove";
	io("$dir/clock")->print(0);

	my $start_dir = getcwd;
	chdir $dir or die "could not enter $dir: $!";
	my ( $output, $exit_code ) = do {
		local $ENV{PATH}               = "$dir/bin:$ENV{PATH}";
		local $ENV{TEST_SHARD_MINUTES} = 300;
		capture_merged {
			system $^X, "-I$XT", "-e", fake_clock(), "-e",
			  "use DepReqs; DepReqs->test_shard";
			return $? >> 8;
		};
	};
	chdir $start_dir or die "could not return to $start_dir: $!";

	my $file     = io("$dir/dm-logs/verdicts.txt");
	my $verdicts = $file->exists ? [ $file->chomp->slurp ] : undef;
	is( { exit_code => $exit_code, verdicts => $verdicts }, \%expected, $name )
	  or diag $output;
	return;
}

# Writes the status log that testing the listed dependents would, and moves the
# clock on by the time that takes.  Dies if the PPI that comes first in PERL5LIB
# isn't the one whose turn it is.
sub fake_prove {
	return "#!$^X\n" . <<'PERL';
use strictures 2;
use IO::All;
use List::Util 'max';

io("calls")->append("$ENV{PERL5LIB}\n");
my $call     = () = io("calls")->slurp;
my $expected = $call % 2 ? "ppi" : "base";
die "call $call should test $expected/lib, but got $ENV{PERL5LIB}\n"
  if $ENV{PERL5LIB} !~ m{^[^:]*/$expected/lib(?::|$)};

my %results = map +( $_->[0] => $_->[$call] ), map [ split / / ],
  io("results")->chomp->slurp;
my @tested = map [ $_, split m{/}, $results{$_} ], io("xt/dependents")->chomp->slurp;
io("clock")->print( io("clock")->all + 60 * max 0, map $_->[2] // 0, @tested );
io("$ENV{PERL_TEST_DM_LOG_DIR}/test-mydeps-$$-status.log")
  ->print( map "$_->[1]: $_->[0]-1.0 - $_->[0]-1.0 - AUTHOR\n",
	grep $_->[1] ne "LOST", @tested );
exit 1;
PERL
}

# Makes time return the seconds in the file clock, which fake_prove moves on.
# It has to run before DepReqs is compiled, or DepReqs keeps the real time.
sub fake_clock {
	return <<'PERL';
use IO::All;
BEGIN { *CORE::GLOBAL::time = sub () { io("clock")->all } }
PERL
}
