# Tests that xt/author/dependent-modules.t, which tests the dependents of PPI in
# the "test dependent modules" workflow, gives up on a dependent that takes
# longer than PERL_TEST_DM_DIST_TIMEOUT. CPAN is faked, with dists that hang at
# different points, so this needs no network and only a few seconds.
use Test2::V0;
use strictures 2;
use experimental qw( signatures postderef );

use Capture::Tiny 'capture_merged';
use Cwd 'getcwd';
use File::Temp 'tempdir';
use IO::All;
use List::Util 'max';

my ( $DIR, $OUTPUT );

run();

sub run {
	skip_all "the time limit needs setsid and pkill" if $^O eq "MSWin32";

	$DIR    = tempdir( CLEANUP => 1 );
	$OUTPUT = test_dependents(
		"Foo-Good"         => "true",
		"Foo-BadPrereq"    => "true",
		"Foo-BadDownload"  => "true",
		"Foo-HangDownload" => "true",
		"Foo-HangPrereq"   => "true",
		"Foo-HangTests"    => hang_in("Foo-HangTests"),
	);

	status_is(
		"Foo-Good",
		"PASS: Foo-Good-1.0 - Foo-Good-1.0 - AUTHOR",
		"a dependent that works passes"
	);
	status_is(
		"Foo-BadPrereq",
		match qr{^UNKNOWN: Foo-BadPrereq-1\.0 .* failed: no such prereq},
		"a dependent whose prereqs fail to install is reported as UNKNOWN"
	);
	my $todo = todo "a dependent that fails to download gets no status";
	status_is(
		"Foo-BadDownload",
		"UNKNOWN: Foo-BadDownload (Giving up on Foo-BadDownload)",
		"a dependent that fails to download is reported with the reason"
	);
	undef $todo;
	$todo = todo "the download has no time limit";
	status_is(
		"Foo-HangDownload",
		"TIMEOUT: Foo-HangDownload (took longer than 2 s)",
		"a dependent whose download hangs runs out of time"
	);
	undef $todo;
	$todo = todo "the prereqs' installs have no time limit";
	status_is(
		"Foo-HangPrereq",
		"TIMEOUT: Foo-HangPrereq (took longer than 2 s)",
		"a dependent whose prereqs hang while installing runs out of time"
	);
	undef $todo;
	$todo = todo "only each build and test step has a time limit";
	status_is(
		"Foo-HangTests",
		"TIMEOUT: Foo-HangTests (took longer than 2 s)",
		"a dependent whose tests hang runs out of time"
	);
	undef $todo;

	$todo = todo "nothing stops what hangs";
	is [ survivors() ], [], "nothing that hung goes on after its time is up";
	undef $todo;

	done_testing;
	return;
}

# Runs the test of the dependents with the given test commands, and waits long
# enough for whatever is left of the hanging ones to show up in survivors
sub test_dependents (%test_commands) {
	for my $dist ( keys %test_commands ) {
		io("$DIR/build/$dist/Makefile")
		  ->assert->print( "all:\n\ntest:\n"
			  . "\t\@$test_commands{$dist}\n"
			  . "\t\@echo Result: PASS\n" );
	}
	io("$DIR/xt/dependents")
	  ->assert->print( map "$_\n", sort keys %test_commands );
	io("$DIR/logs")->mkpath;
	io("$DIR/survivors")->mkpath;
	io("$DIR/FakeCPAN.pm")->print( fake_cpan() );

	my $script    = getcwd . "/xt/author/dependent-modules.t";
	my $start_dir = getcwd;
	die "could not enter $DIR: $!" unless    #
	  chdir $DIR;
	my $hangs_end = time + 9;
	my $output    = capture_merged {
		local $ENV{TEST_DEPENDENTS}           = 1;
		local $ENV{PERL_TEST_DM_PROCESSES}    = 6;
		local $ENV{PERL_TEST_DM_TIMEOUT}      = 60;
		local $ENV{PERL_TEST_DM_DIST_TIMEOUT} = 2;
		local $ENV{PERL_TEST_DM_LOG_DIR}      = "$DIR/logs";
		local $ENV{HANG}                      = hang_in("Foo-HangPrereq");
		system $^X, "-I$DIR", "-MFakeCPAN", $script;
		sleep max 0, $hangs_end - time;
	};
	die "could not return to $start_dir: $!" unless    #
	  chdir $start_dir;
	return $output;
}

# A shell command that takes 6 s, and leaves a file if nothing stops it
sub hang_in ($dist) { "sleep 6; touch $DIR/survivors/$dist" }

sub survivors { map $_->filename, io("$DIR/survivors")->all_files }

sub status_is ( $dist, $status, $name ) {
	my ($log) = glob "$DIR/logs/*-status.log";
	is [ grep /^\w+: $dist\b/, io($log)->chomp->slurp ], [$status], $name
	  or diag $OUTPUT;
	return;
}

# Replaces the parts of Test::DependentModules that use CPAN.pm.  A dist's name
# says what goes wrong with it.
sub fake_cpan {
	return <<'PERL';
package FakeCPAN;
use strictures 2;
use experimental qw( signatures postderef );
use Test::DependentModules ();

no warnings 'redefine';
*Test::DependentModules::_load_cpan  = sub { };
*Test::DependentModules::_get_distro = sub ($module) {
	my $dist = $module =~ s/::/-/gr;
	die "Giving up on $dist\n" if $dist eq "Foo-BadDownload";
	sleep 6                    if $dist eq "Foo-HangDownload";
	return bless { name => $dist }, __PACKAGE__;
};

sub base_id ($self) { "$self->{name}-1.0" }
sub dir     ($self) { "build/$self->{name}" }
sub author  ($self) { $self }
sub id      ($self) { "AUTHOR" }
sub undelay ($self) { }
sub make    ($self) { }
sub notest  ($self) { }

sub unsat_prereq ( $self, $phase ) {
	return                     if $phase ne "later";
	die "no such prereq\n"     if $self->{name} eq "Foo-BadPrereq";
	return ["Foo::SlowPrereq"] if $self->{name} eq "Foo-HangPrereq";
	return;
}

sub install ($self) { system $ENV{HANG} }

1;
PERL
}
