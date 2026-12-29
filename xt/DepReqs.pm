package    #
  DepReqs;

use 5.020;
use strictures 2;
use experimental qw( signatures postderef );

use HTTP::Tiny;
use JSON::PP 'decode_json';
use IO::All;
use List::Util qw( min uniqstr );
use Time::Piece;
use Time::Seconds 'ONE_WEEK';
use IO::Uncompress::Unzip qw( unzip $UnzipError );
use GitHub::Actions;
use Dist::Metadata;
use Cwd 'getcwd';
use DepReqs::Status 'read_status';
use File::Temp 'tempdir';
use File::Basename 'basename';
use IPC::System::Simple 'capturex';
use Devel::Confess;
use Digest::MD5 'md5';

use constant DEFAULT_MAX_LEVEL => 10;
use constant RETESTS           => 3;

our $fetch_tries = 12;
our $index_tries = 8;

1;

__PACKAGE__->run(@ARGV) unless caller;

sub exclusions {    # this lists USERs of ppi, their DEPs go below
	qr@^(
        # don't remember why i excluded these
        Apache2-SSI|Devel-IPerl|Padre
        # fails tests regarding directory write permissions, probably not PPI
        |Devel-Examine-Subs
        # their dependencies don't even install
        |Devel-ebug-HTTP|Padre-Plugin-ParserTool|Devel-PerlySense|PPI-Tester
        |Acme-ReturnValue|Bot-BasicBot-Pluggable-Module-Gitbot|Pinwheel
        |Dist-Zilla-Plugin-MetaProvides-Package|Dist-Zilla-Plugin-Readme-Brief
        |Apache2-PPI-HTML|Net-Kafka-Producer-Avro|App-DrivePlayer
        # author parsing issue
        |Spellunker-Perl
        # takes too long
        |RPerl
        # tests take longer than the rest of its shard, and fail with any PPI
        |App-karr
        # tests hang until PERL_TEST_DM_TIMEOUT stops them, with any PPI
        |WebSocket
        # tests hang like that without Sereal.  Can go once a release after 0.003 has
        # https://github.com/Troglodyne-Internet-Widgets/app-fperlcritic/pull/4
        |App-fperlcritic
        # t/31engine-move-overhead.t measures time and fails at random, with any PPI
        |Chess-Plisco
        # broken on cpan
        |Acme-VarMess|Module-Checkstyle|MooseX-Documenter|Perl-Achievements
        |Perl-Metrics|Ravenel|Test-LocalFunctions|UML-Class-Simple
        |Test2-Plugin-DBBreak|Catalyst-View-EmbeddedPerl-PerRequest-ValiantRole
        # maybe broken on cpan
        |App-Grepl|App-Midgen|App-PRT|Pod-Weaver-Section-SQL
        # investigate
        |Class-Discover|Devel-Decouple|File-PackageIndexer|Perl-Signature
        |Perl-Squish|Perl-ToPerl6|Test-Declare
        # RT 76417
        |Devel-Graph
        # meeds Class::Gomor as dep
        |Metabrik
        # depends on RPerl
        |MLPerl
        # RT 129344
        |Module-AnyEvent-Helper
        # i'd rather spend the time on more broad users
        |Dist-Zilla-PluginBundle-.*|Task-.*|Acme-.*
        # requires modules that fail to install via cpm
        |Bundle-BDFOY|CHI-Driver-MongoDB|Mail-SpamAssassin|MyCPAN-Indexer
        |Net-API-Stripe-WebHook-Apache|Bencher-Scenario-Serializers|Bio-RNA-RNAaliSplit
        |Kafka|Mail-Milter-Authentication|Provision-Unix|Graphics-GVG-OpenGLRenderer
        |MarpaX-Demo-StringParser|MarpaX-Languages-Dash|App-depak Bio-ViennaNGS
        |Dist-Zilla-App-Command-Authordebs|Hyper-Developer|NIST-NVD-Store-SQLite3
        |WWW-AdventCalendar|App-depak|Bio-ViennaNGS|Dist-Zilla-Plugin-Manifest-Write
        |Game-Asset-GVG-OpenGL|Perl-PrereqScanner-Scanner-Hint
        # requires modules that don't resolve
        |Dist-Zilla-PluginBundle-Author-VDB
        # fail on master
        | Dallycot | Devel-Trepan | Devel-Trepan-Disassemble | Dist-Zilla-MintingProfile-FB11
        | Dist-Zilla-Plugin-ChangelogFromGit-CPAN-Changes | Dist-Zilla-Plugin-DistBuild
        | Dist-Zilla-Plugin-MakeMaker-IncShareDir | Dist-Zilla-Plugin-Prereqs-From-cpmfile
        | Farabi | GraphViz2-Marpa | GraphViz2-Marpa-PathUtils | Graphics-GVG-SVG
        | Kafka-Producer-Avro | MarpaX-Languages-PowerBuilder | Net-Async-OpenExchRates
        | Perl-Critic-Policy-PreferredModules | Pg-Corruption | PowerBuilder-DataWindow
        | Test-Kwalitee-Extra | Test-Legal | Test-Perl-Metrics-Simple
    )$@x
}

sub cpm_install_fails {    # this lists first-level DEPs of USERs
	qr@^(
        Apache2::Const | AptPkg::Cache | AptPkg::Config | BSON::XS | Code::Splice
        | Config::ApacheFile | Data::Dump::Steamer | Devel::MyDebugger
        | Dist::Zilla::Plugin::Test::NewVersion | Git::Github::Creator | Hook::Lex::Wrap
        | JSON::Parser::Regexp | JSON::Rabbit | MacOSX::Alias | Module::NotThere
        | Mojo::Promise::Rile::HigherOrder | NicTool | Parse::DebianChangelog | PathTools
        | PeGS::PDF | Perl::Critic::DEVELOPER | Pod::Simple::Subclassing | Proc::ProcessTable
        | RNA | Razor2::Client::Agent | Some::Module | Tie::File::Timestamp | WordPress::Grep
        | die | perlbench | ptkdb | require | GraphViz2 | Bio::DB::Sam | File::LibMagic
        | OpenGL | Perl::Squish | Text::VimColor | DhMakePerl::Utils | HTTP::Server::Simple::Static
        | Pod::Elemental::Transformer::VimHTML | Dist::Zilla::PluginBundle::Author::VDB
        | Graphics::GVG::OpenGLRenderer
    )$@x
}

sub undeclared_prereqs {    # modules that dists need, but don't declare
	return (
		# finds MooseX::Getopt's NoGetopt trait only with this installed
		"App-Syndicator" => ["MooseX::Types::Path::Class"],
		# Can go once a release of OpenTracing-Role has a fix for
		# https://github.com/Perceptyx/perl-opentracing-roles/issues/8
		"OpenTracing-AutoScope" => ["syntax"],
	);
}

sub run ( $class, $max_level = DEFAULT_MAX_LEVEL ) {
	$class->write_dependents($max_level);
	$class->prepare_shard( 0, 1 );
	return;
}

# The list changes little from day to day, so one an earlier run made in the
# last week will do.  MetaCPAN's reverse dependencies are also sometimes down
# for longer than the retries in fetch last, and then an older list will do.
# A scheduled run makes a new list anyway, for the week's other runs to reuse,
# and so does a run that sets NEW_LIST.
sub provide_dependents ( $class, $max_level = DEFAULT_MAX_LEVEL ) {
	my $earlier = $class->newest_earlier_list("new-dependents");
	return $class->reuse_list( $earlier, "it is less than a week old" )
	  if $earlier
	  and $max_level == DEFAULT_MAX_LEVEL
	  and not $class->wants_new_list
	  and $class->is_from_last_week($earlier);

	my $fallback  = $earlier // $class->newest_earlier_list("dependents");
	my $generated = do {
		# with a list to fall back to, waiting out an outage only delays the run
		local $fetch_tries = $fallback ? 3 : $fetch_tries;
		eval { $class->write_dependents($max_level); 1 };
	};

	# later runs reuse only lists made from MetaCPAN, or a reused list would
	# stay less than a week old forever
	if ($generated) {
		io("xt/dependents")->copy("xt/new-dependents");
		return;
	}
	warn $@;
	return $class->reuse_list( $fallback,
		"MetaCPAN failed, so its max_level may differ" )
	  if $fallback;
	return $class->reuse_committed_list;
}

sub newest_earlier_list ( $class, $name ) {
	my $artifacts =
	  $class->fetch_github_json("actions/artifacts?name=$name&per_page=100");
	my ($newest) =
	  grep +( !$_->{expired} and $_->{workflow_run}{id} ne $github{RUN_ID} ),
	  $artifacts->{artifacts}->@*;
	return $newest;
}

sub wants_new_list ($class)    #
{ $ENV{NEW_LIST} or ( $github{EVENT_NAME} // "" ) eq "schedule" }

sub is_from_last_week ( $class, $artifact ) {
	my $created =
	  Time::Piece->strptime( $artifact->{created_at}, "%Y-%m-%dT%H:%M:%SZ" );
	return time - $created->epoch < ONE_WEEK;
}

sub reuse_list ( $class, $artifact, $reason ) {
	my $run = $artifact->{workflow_run}{id};
	my $storage =
	  $class->fetch( $artifact->{archive_download_url}, $class->github_http );
	my $zip = $class->fetch( $storage->{headers}{location} )->{content};
	die "unzipping the list of run $run failed: $UnzipError\n" unless    #
	  unzip \$zip => "xt/dependents", Name => $artifact->{name};
	$class->drop_excluded;
	return $class->report( "This run tests the dependents listed by run $run"
		  . " at $artifact->{created_at}, because $reason." );
}

sub report ( $class, $message ) {
	say $message;
	add_to_job_summary($message) if $github{STEP_SUMMARY};
	return;
}

# Artifacts expire after 90 days, so a list kept in the repository is the last
# resort.  Refresh it now and then from a run's new-dependents artifact.
sub reuse_committed_list ($class) {
	io("xt/committed-dependents")->copy("xt/dependents");
	$class->drop_excluded;
	return $class->report( "This run tests the dependents in"
		  . " xt/committed-dependents, because MetaCPAN failed"
		  . " and no earlier run kept a list." );
}

# Drops the dists that were excluded after the reused list was made, so that an
# exclusion works from the next run on.  The dists that only depend on PPI
# through them stay until the list is made anew.
sub drop_excluded ($class) {
	my $exclude = $class->exclusions;
	my @kept    = grep !/$exclude/, io("xt/dependents")->chomp->slurp;
	io("xt/dependents")->print( map "$_\n", @kept );
	return;
}

sub write_dependents ( $class, $max_level ) {
	my @levels = $class->dependents_by_level($max_level);
	say "level $_: " . $levels[ $_ - 1 ]->@* . " dependents" for 1 .. @levels;
	io("xt/dependents")->print( map "$_\n", sort map $_->@*, @levels );
	return;
}

sub prepare_shard ( $class, $index, $count ) {
	my @all  = io("xt/dependents")->chomp->slurp;
	my @mine = grep $class->shard_of( $_, $count ) == $index, @all;
	say "shard $index of $count: " . @mine . " of " . @all . " dependents";

	$class->load_cpan_index;
	my $cpm_fails  = $class->cpm_install_fails;
	my %undeclared = $class->undeclared_prereqs;
	my ( @testable, @requires );
	for my $dist (@mine) {
		my @prereqs = $class->prereqs($dist);
		if ( my @fails = grep /$cpm_fails/, @prereqs ) {
			say "skipping $dist, its prereqs fail to install: @fails";
			next;
		}
		push @testable, $dist;
		push @requires, @prereqs, ( $undeclared{$dist} // [] )->@*;
	}

	# Test::DependentModules dies on dists whose author isn't in the CPAN index,
	# which in a parallel run loses the dist's result silently
	my %known = map +( $_ => 1 ), grep $class->has_known_author($_), @testable;
	say "skipping $_, its author is not in the CPAN index"
	  for grep !$known{$_}, @testable;
	my @known = grep $known{$_}, @testable;

	io("xt/dependents")->print( map "$_\n", @known );
	my @install = uniqstr sort "PPI", $class->ppi_prereqs, @requires;
	io("xt/cpanfile")->print( map qq[requires "$_";\n], @install );
	printf "testing %d dependents, pre-installing %d modules\n",
	  scalar @known, scalar @install;
	return;
}

# Picks the shard from the dist's name instead of its place in the list, so that
# a dist joining or leaving the list keeps the others in their shards, and each
# shard's cached prereqs still fit.
sub shard_of ( $class, $dist, $count ) { unpack( "N", md5($dist) ) % $count }

# Reloads the CPAN index until it has PPI, and stops the shard when it never
# does, because CPAN.pm only warns when it can't fetch the index, and
# Test::DependentModules hides that.  With an empty index no dependent gets
# prereqs, so CPAN.pm installs them all while the dependents are tested, which
# takes much longer and counts towards PERL_TEST_DM_DIST_TIMEOUT.
sub load_cpan_index ($class) {
	require Test::DependentModules;
	Test::DependentModules::_load_cpan();
	for my $try ( 1 .. $index_tries ) {
		return if $class->cpan_distribution("PPI");
		die "the CPAN index still has no PPI after $index_tries tries\n"
		  if $try == $index_tries;
		my $wait = min( 2**$try, 300 );
		warn "the CPAN index has no PPI, reloading it in ${wait}s\n";
		sleep $wait;
		CPAN::Index->reload("force");
	}
	return;
}

# Lists the modules that the PPI under test and the base load, because the
# dependents only pull in the prereqs of the released PPI, so a PPI that adds or
# replaces a dependency would fail to load.  Unlike AutoPrereqs, this ignores
# the skips in dist.ini, which only adds a few optional modules.
sub ppi_prereqs ($class) {
	require Perl::PrereqScanner;
	my $scanner = Perl::PrereqScanner->new;
	my @modules = map $scanner->scan_file("$_")->required_modules,
	  grep /\.pm$/, map io->dir($_)->All_Files, grep -d, "ppi/lib", "base/lib";
	return sort grep !/^(?:perl|PPI(?:::.+)?)$/, uniqstr @modules;
}

sub dependents_by_level ( $class, $max_level ) {
	my $exclude = $class->exclusions;
	my %seen    = ( PPI => 1 );
	my ( @work, @levels ) = ("PPI");
	for ( 1 .. $max_level ) {
		@work = sort grep !$seen{$_}++, grep !/$exclude/,
		  map $class->reverse_dependencies($_), @work;
		last if not @work;
		push @levels, [@work];
	}
	return @levels;
}

sub reverse_dependencies ( $class, $dist ) {
	my ( $page, @dependents ) = (0);
	while (1) {
		$page++;
		my $result = $class->fetch_json(    #
			"reverse_dependencies/dist/$dist?page=$page&page_size=500"
		);
		my @found = map $_->{distribution}, $result->{data}->@*;
		push @dependents, @found;
		return @dependents if not @found or @dependents >= $result->{total};
	}
}

# Reads the prereqs from the tarball on a CPAN mirror instead of asking MetaCPAN,
# whose API is sometimes down for hours.  Dists the CPAN index can't resolve get
# none, since Test::DependentModules reports those itself.
sub prereqs ( $class, $dist ) {
	my $distribution = $class->cpan_distribution($dist)              or return;
	my $tarball      = $class->download_tarball( $distribution->id ) or return;
	my $meta         = eval { Dist::Metadata->new( file => $tarball )->meta };
	if ( not $meta ) {
		warn "reading the prereqs of $dist failed: $@";
		return;
	}
	my $prereqs = $meta->effective_prereqs;
	return grep $_ ne "perl",
	  map $prereqs->requirements_for( $_, "requires" )->required_modules,
	  qw( configure build test runtime );
}

sub cpan_distribution ( $class, $dist ) {
	( my $module = $dist ) =~ s/-/::/g;
	my @modules = CPAN::Shell->expand( Module => $module );
	return if @modules != 1;
	return $modules[0]->distribution;
}

sub download_tarball ( $class, $id ) {
	state $dir = tempdir( CLEANUP => 1 );
	my $tarball = "$dir/" . basename $id;
	my $content =
	  eval { $class->fetch("https://www.cpan.org/authors/id/$id")->{content} };
	if ( not defined $content ) {
		warn $@;
		return;
	}
	io($tarball)->binary->print($content);
	return $tarball;
}

sub has_known_author ( $class, $dist ) {
	my $distribution = $class->cpan_distribution($dist) or return 1;
	return $distribution->author ? 1 : 0;
}

# Compares a branch with the commit where it left master, because master may
# have fixed or broken dependents since then.  A commit on master is compared
# with the release before it.
sub choose_base ($class) {
	my $ppi  = $class->ppi_git( "rev-parse",  "HEAD" );
	my $base = $class->ppi_git( "merge-base", "HEAD", "origin/master" );
	if ( $base eq $ppi ) {
		my $release = $class->ppi_git(    #
			qw( describe --tags --abbrev=0 --match v[0-9]* HEAD^ )
		);
		$base = $class->ppi_git( "rev-parse", "$release^{commit}" );
	}
	say "comparing PPI $ppi with $base";
	set_output( base => $base );
	return;
}

sub ppi_git ( $class, @args )    #
{ capturex( "git", "-C", "ppi", @args ) =~ s/\n\z//r }

# Many dependents fail whatever PPI does, and some fail at random.  So only those
# count as regressions that fail with the PPI under test and work with the base
# every single time, over several retests.
#
# Retests start only while they likely end within TEST_SHARD_MINUTES, guessing
# that each takes as long as the first run, which tested every dependent.  So a
# PPI that makes many dependents hang leaves time to write the verdicts before
# the job's time limit cancels it, and the suspects left stay regressions.
sub test_shard ($class) {
	local $| = 1;    # keeps the output in order with that of prove
	my $started    = time;
	my @dependents = io("xt/dependents")->chomp->slurp;
	my $first      = $class->test_with( ppi => "dm-logs", @dependents );
	# Stops at a first run that broke as a whole, because it would make every
	# dependent a suspect, and retesting them all takes far longer than the
	# broken run, which could cancel the job before it writes the verdicts.  A
	# broken retest needs no stop, since lost results never clear suspects.
	die "testing with ppi/lib gave no results\n"
	  if @dependents and not grep $_ ne "MISSING", values $first->%*;
	my @failed        = grep !$class->works( $first->{$_} ), @dependents;
	my %statuses      = map +( $_ => ["ppi $first->{$_}"] ), @failed;
	my %verdict       = map +( $_ => "REGRESSION" ), @failed;
	my $retests_until = $started + 60 * ( $ENV{TEST_SHARD_MINUTES} // "Inf" )  #
	  - ( time - $started );

  RETEST: for my $retest ( 1 .. RETESTS ) {
		for my $ppi (qw( base ppi )) {
			my @suspects = grep $verdict{$_} eq "REGRESSION", @failed;
			if ( time > $retests_until ) {
				push $statuses{$_}->@*, "out of time" for @suspects;
				last RETEST;
			}
			my $status =
			  $class->test_with( $ppi, "dm-logs/retest-$retest-$ppi",
				@suspects );
			push $statuses{$_}->@*, "$ppi $status->{$_}" for @suspects;
			# never clears a suspect on a lost result, which shows nothing
			my @cleared =
			  grep +( $status->{$_} ne "MISSING"
				  and ( $class->works( $status->{$_} ) xor $ppi eq "base" ) ),
			  @suspects;
			my $reason = $retest == 1 && $ppi eq "base" ? "KNOWN" : "FLAKY";
			$verdict{$_} = $reason for @cleared;
		}
	}

	my @verdicts =
	  map "$verdict{$_}: $_ (" . join( ", ", $statuses{$_}->@* ) . ")",
	  @failed;
	say for "", @verdicts;
	io("dm-logs/verdicts.txt")->assert->print( map "$_\n", @verdicts );
	error($_) for grep /^REGRESSION/, @verdicts;
	exit_action();
}

# Returns the status of each dist when tested with the PPI checked out in $ppi
sub test_with ( $class, $ppi, $log_dir, @dists ) {
	return {} if not @dists;
	start_group( "testing " . @dists . " dependents with $ppi/lib" );
	my $dir = getcwd;
	io($log_dir)->rmtree if -d $log_dir;
	io($log_dir)->mkpath;
	io("xt/dependents")->print( map "$_\n", @dists );
	{
		local $ENV{PERL5LIB} = join ":", "$dir/$ppi/lib",
		  "$dir/local/lib/perl5", $ENV{PERL5LIB} // ();
		local $ENV{PERL_TEST_DM_LOG_DIR} = "$dir/$log_dir";
		# fails whenever a dependent does, so only the log tells what happened
		system qw( prove --norc xt/author/dependent-modules.t );
	}
	end_group();
	my ($log) = glob "$log_dir/*-status.log";
	my $status = $log ? read_status($log) : {};
	return +{ map +( $_ => $status->{$_} // "MISSING" ), @dists };
}

sub works ( $class, $status ) { $status =~ /^(?:PASS|WARN)$/ }

sub http ($class) { state $http = HTTP::Tiny->new( timeout => 60 ) }

# The token lives in the client rather than in arguments, which Devel::Confess
# would print, and the client doesn't follow redirects, which would carry the
# token to the storage that artifact downloads redirect to
sub github_http ($class) {
	state $http = HTTP::Tiny->new(
		timeout         => 60,
		max_redirect    => 0,
		default_headers => {
			Authorization => "Bearer $github{TOKEN}",
			Accept        => "application/vnd.github+json",
		},
	);
}

sub fetch_json ( $class, $path ) {
	return decode_json $class->fetch("https://fastapi.metacpan.org/v1/$path")
	  ->{content};
}

sub fetch_github_json ( $class, $path ) {
	my $url = "https://api.github.com/repos/$github{REPOSITORY}/$path";
	return decode_json $class->fetch( $url, $class->github_http )->{content};
}

sub fetch ( $class, $url, $http = $class->http ) {
	for my $try ( 1 .. $fetch_tries ) {
		my $response = $http->get($url);
		return $response if $response->{status} < 400;
		die "giving up on $url: $response->{status} $response->{reason}\n"
		  if $try == $fetch_tries
		  or $response->{status} == 404;
		my $retry_after = $response->{headers}{"retry-after"} // "";
		my $wait = $retry_after =~ /^\d+$/ ? $retry_after : min( 2**$try, 300 );
		warn "fetching $url failed: $response->{status}, retry in ${wait}s\n";
		sleep $wait;
	}
}
