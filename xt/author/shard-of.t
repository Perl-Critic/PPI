# Tests DepReqs->shard_of, which picks the shard of the "test dependent modules"
# workflow that tests a dist.
use Test2::V0;
use strictures 2;
use experimental qw( signatures postderef );

use IO::All;
use lib "xt";
use DepReqs;

run();

sub run {
	my $todo = todo "a dist's shard depends on its place in the list";
	# a different shard would leave the dist's prereqs out of its shard's cache
	is eval { DepReqs->shard_of( "Perl-Critic", 20 ) }, 13,
	  "a dist's shard follows from its name";
	is eval { DepReqs->shard_of( "Chess-Plisco", 20 ) }, 4,
	  "another dist's shard follows from its name";
	is eval { DepReqs->shard_of( "Perl-Critic", 7 ) }, 1,
	  "a dist's shard with another number of shards";

	my @sizes = (0) x 20;
	$sizes[ eval { DepReqs->shard_of( $_, 20 ) } // 0 ]++
	  for io("xt/committed-dependents")->chomp->slurp;
	is [ grep +( $_ < 40 or $_ > 100 ), @sizes ], [],
	  "each of 20 shards gets about a 20th of the dependents";
	undef $todo;

	done_testing;
	return;
}
