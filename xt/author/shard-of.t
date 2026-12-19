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
	# a different shard would leave the dist's prereqs out of its shard's cache
	is +DepReqs->shard_of( "Perl-Critic", 20 ), 13,
	  "a dist's shard follows from its name";
	is +DepReqs->shard_of( "Chess-Plisco", 20 ), 4,
	  "another dist's shard follows from its name";
	is +DepReqs->shard_of( "Perl-Critic", 7 ), 1,
	  "a dist's shard with another number of shards";

	my @sizes = (0) x 20;
	$sizes[ DepReqs->shard_of( $_, 20 ) ]++
	  for io("xt/committed-dependents")->chomp->slurp;
	is [ grep +( $_ < 40 or $_ > 100 ), @sizes ], [],
	  "each of 20 shards gets about a 20th of the dependents";

	done_testing;
	return;
}
