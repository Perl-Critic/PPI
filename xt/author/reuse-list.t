# Tests that DepReqs leaves out excluded dists when a run of the "test dependent
# modules" workflow reuses a list of dependents, which can be older than the
# exclusion.
use Test2::V0;
use strictures 2;
use experimental qw( signatures postderef );

use Capture::Tiny 'capture_merged';
use Cwd 'getcwd';
use File::Temp 'tempdir';
use IO::All;
use IO::Compress::Zip qw( zip $ZipError );
use lib "xt";
use DepReqs;

run();

sub run {
	my $start_dir = getcwd;
	my $dir       = tempdir( CLEANUP => 1 );
	die "could not enter $dir: $!" unless    #
	  chdir $dir;

	my $todo = todo "reused lists keep the dists that were excluded later";
	is list_from_repository("Acme-Example\nPerl-Critic\nRPerl\n"),
	  "Perl-Critic\n", "a list from the repository loses its excluded dists";
	is list_from_earlier_run("Perl-Critic\nPerl-Tidy\nWebSocket\n"),
	  "Perl-Critic\nPerl-Tidy\n",
	  "a list from an earlier run loses its excluded dists";
	undef $todo;

	die "could not return to $start_dir: $!" unless    #
	  chdir $start_dir;
	done_testing;
	return;
}

sub list_from_repository ($list) {
	io("xt/committed-dependents")->assert->print($list);
	capture_merged { DepReqs->reuse_committed_list };
	return io("xt/dependents")->all;
}

# GitHub answers the request for an artifact with a redirect to its zip file
sub list_from_earlier_run ($list) {
	die "zipping the list failed: $ZipError" unless    #
	  zip \$list => \my $zip, Name => "dependents";
	my %responses = (
		artifact => { headers => { location => "storage" } },
		storage  => { content => $zip },
	);
	no warnings 'redefine';
	local *DepReqs::fetch       = sub ( $class, $url, @ ) { $responses{$url} };
	local *DepReqs::github_http = sub ($class) { };
	capture_merged {
		DepReqs->reuse_list(
			{
				name                 => "dependents",
				archive_download_url => "artifact",
				created_at           => "2026-12-12T00:00:00Z",
				workflow_run         => { id => 1 },
			},
			"this is a test"
		)
	};
	return io("xt/dependents")->all;
}
