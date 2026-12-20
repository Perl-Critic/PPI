use Test2::V0;
use strictures 2;
use experimental 'signatures';

use Test::DependentModules 'test_modules';
use Devel::Confess;
use File::Temp;
use POSIX ();
use IO::All;
use Storable qw( retrieve store );

skip_all "ENV var TEST_DEPENDENTS not set" if not $ENV{TEST_DEPENDENTS};

# duplicate error output into an array for later printing
my @error_log;
my $old_log = \&Test::DependentModules::_error_log;
my $new_log = sub { push @error_log, @_; $old_log->(@_); };
{ no warnings 'redefine'; *Test::DependentModules::_error_log = $new_log; }

# some dependents wait for input or never finish, which blocks a parallel slot
# until the job is cancelled, so give each make and make test a time limit
if ( my $limit = $ENV{PERL_TEST_DM_TIMEOUT} ) {
    my $old_run3 = \&IPC::Run3::run3;
    my $new_run3 = sub {
        my ( $command, @rest ) = @_;
        $old_run3->( [ "timeout", "-k", 60, $limit, $command->@* ], @rest );
    };
    no warnings 'redefine';
    *Test::DependentModules::run3 = $new_run3;
}

# downloads and installs of prereqs can hang as well, so give each dependent a
# time limit for everything together
if ( my $limit = $ENV{PERL_TEST_DM_DIST_TIMEOUT} ) {
    my $test_module     = \&Test::DependentModules::test_module;
    my $finish_test     = \&Test::DependentModules::_finish_test;
    my $new_test_module = sub ( $dist, $pm = undef ) {
        my $results = results_within( $limit, $dist, $test_module );
        $finish_test->( $pm, $results );
    };
    no warnings 'redefine';
    *Test::DependentModules::test_module = $new_test_module;
}

# Keeps CPAN.pm from installing the modules that the dependents and their
# prereqs only recommend, because it builds them anew in every test round, which
# takes minutes for the likes of PDL and Prima.  The shard's own install of the
# prereqs leaves them out as well.
Test::DependentModules::_load_cpan();
$CPAN::Config->{recommends_policy} = 0;

my @deps = split /\n/, io("xt/dependents")->all;
test_modules @deps;

my $error_log = join "\n", @error_log;
my $fails     = join "\n", $error_log =~ /(FAIL: .*\w+)$/mg;

diag "\n\n---------- ERROR LOG START -----------\n\n",
  @error_log,
  "\n\n---------- FAILS: -----------\n\n",
  $fails,
  "\n\n---------- ERROR LOG END -----------\n\n";

done_testing;

# Tests the dist in a process of its own, which hands the results back in a
# file, and stops it with everything it started when the time is up
sub results_within ( $limit, $dist, $test_module ) {
    my $file = File::Temp->new;
    die "could not fork: $!" unless    #
      defined( my $pid = fork );
    if ( not $pid ) {
        POSIX::setsid;
        store_results( $file, $dist, $test_module );
        POSIX::_exit 0;
    }
    my $in_time = eval {
        local $SIG{ALRM} = sub { die "time is up\n" };
        alarm $limit;
        waitpid $pid, 0;
        alarm 0;
        1;
    };
    if ( not $in_time ) {
        # kills the session instead of the process group, because the timeout
        # command puts the build and the tests into groups of their own
        system "pkill", "-KILL", "-s", $pid;
        waitpid $pid, 0;
        return {
            name    => $dist,
            passed  => 0,
            summary => "TIMEOUT: $dist (took longer than $limit s)",
        };
    }
    return retrieve "$file" if -s "$file";
    return { name => $dist, skipped => "its test ended without a result" };
}

# Also stores an exception, such as from a failed download, because that would
# otherwise end the process without a result
sub store_results ( $file, $dist, $test_module ) {
    no warnings 'redefine';
    local *Test::DependentModules::_finish_test =
      sub ( $pm, $results ) { store $results, "$file" };
    store { name => $dist, skipped => ( split /\n/, $@ )[0] }, "$file"
      if not eval { $test_module->($dist); 1 };
    return;
}
