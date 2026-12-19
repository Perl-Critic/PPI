use Test2::V0;
use strictures 2;

use Test::DependentModules 'test_modules';
use Devel::Confess;
use IO::All;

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
