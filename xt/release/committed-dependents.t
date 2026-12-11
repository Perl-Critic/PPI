use strict;
use warnings;
use Test::More;

# dzil runs this in its build directory, so the path is given from the top of
# the git checkout; outside a checkout there is no history to check
my $last_change = `git log -1 --format=%ct -- :/xt/committed-dependents 2>&1`;
plan skip_all => "needs a git checkout" if $? or $last_change !~ /^\d+$/;

my $days = int( ( time - $last_change ) / 86400 );
ok $days < 183, "xt/committed-dependents is less than half a year old"
  or diag
  "It is $days days old.  Refresh it from a recent test-dependents run:\n"
  . "  gh run download RUN_ID -R Perl-Critic/PPI -n new-dependents -D xt\n"
  . "  mv xt/new-dependents xt/committed-dependents\n";

done_testing;
