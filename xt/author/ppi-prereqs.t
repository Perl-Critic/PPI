# Tests DepReqs->ppi_prereqs, which lists the modules that the PPI under test
# and the base PPI load, so that a dependents shard installs them even when the
# released PPI doesn't need them.
use Test2::V0;
use strictures 2;
use experimental qw( signatures postderef );

use Cwd 'getcwd';
use File::Temp 'tempdir';
use IO::All;
use lib "xt";
use DepReqs;

run();

sub run {
	my $start_dir = getcwd;
	my $dir       = tempdir( CLEANUP => 1 );
	die "could not enter $dir: $!" unless    #
	  chdir $dir;
	write_checkouts();

	my $todo = todo "shards install only the prereqs of the released PPI";
	is [ eval { DepReqs->ppi_prereqs } ],
	  [qw( List::Util Params::SomeUtil Params::Util strict )],
	  "the modules that the PPI under test and the base load";
	undef $todo;

	die "could not return to $start_dir: $!" unless    #
	  chdir $start_dir;
	done_testing;
	return;
}

# Writes into the current folder, because IO::All's assert creates missing
# folders on the current drive, and on Windows the temp folder can be on another
sub write_checkouts {
	io("ppi/lib/PPI.pm")->assert->print(<<'PERL');
package PPI;
use 5.006;
use strict;
use Params::SomeUtil 1.08 '_INSTANCE';
use PPI::Token ();
1;
PERL
	io("ppi/lib/PPI/Token.pm")->assert->print(<<'PERL');
package PPI::Token;
use List::Util 1.33 ();
1;
PERL
	io("ppi/t/basic.t")->assert->print("use Test::More;\n");
	io("base/lib/PPI.pm")->assert->print(<<'PERL');
package PPI;
use Params::Util '_INSTANCE';
1;
PERL
	return;
}
