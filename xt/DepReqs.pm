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
use GitHub::Actions       qw( %github add_to_job_summary );
use Dist::Metadata;
use File::Temp 'tempdir';
use File::Basename 'basename';
use Devel::Confess;

use constant DEFAULT_MAX_LEVEL => 10;

our $fetch_tries = 12;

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
        # https://github.com/Perceptyx/perl-opentracing-roles/issues/8
        |OpenTracing-AutoScope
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
        # https://github.com/uperl/Perl-Critic-Plicease/pull/9
        | Perl-Critic-Plicease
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

sub run ( $class, $max_level = DEFAULT_MAX_LEVEL ) {
    $class->write_dependents($max_level);
    $class->prepare_shard( 0, 1 );
    return;
}

# The list changes little from day to day, so one an earlier run made in the
# last week will do.  MetaCPAN's reverse dependencies are also sometimes down
# for longer than the retries in fetch last, and then an older list will do.
sub provide_dependents ( $class, $max_level ) {
    my $earlier = $class->newest_earlier_list("new-dependents");
    return $class->reuse_list( $earlier, "it is less than a week old" )
      if $earlier
      and $max_level == DEFAULT_MAX_LEVEL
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
    return $class->report( "This run tests the dependents in"
          . " xt/committed-dependents, because MetaCPAN failed"
          . " and no earlier run kept a list." );
}

sub write_dependents ( $class, $max_level ) {
    my @levels = $class->dependents_by_level($max_level);
    say "level $_: " . $levels[ $_ - 1 ]->@* . " dependents" for 1 .. @levels;
    io("xt/dependents")->print( map "$_\n", sort map $_->@*, @levels );
    return;
}

sub prepare_shard ( $class, $index, $count ) {
    my @all  = io("xt/dependents")->chomp->slurp;
    my @mine = @all[ grep $_ % $count == $index, 0 .. $#all ];
    say "shard $index of $count: " . @mine . " of " . @all . " dependents";

    require Test::DependentModules;
    Test::DependentModules::_load_cpan();
    my $cpm_fails = $class->cpm_install_fails;
    my ( @testable, @requires );
    for my $dist (@mine) {
        my @prereqs = $class->prereqs($dist);
        if ( my @fails = grep /$cpm_fails/, @prereqs ) {
            say "skipping $dist, its prereqs fail to install: @fails";
            next;
        }
        push @testable, $dist;
        push @requires, @prereqs;
    }

    # Test::DependentModules dies on dists whose author isn't in the CPAN index,
    # which in a parallel run loses the dist's result silently
    my %known = map +( $_ => 1 ), grep $class->has_known_author($_), @testable;
    say "skipping $_, its author is not in the CPAN index"
      for grep !$known{$_}, @testable;
    my @known = grep $known{$_}, @testable;

    io("xt/dependents")->print( map "$_\n", @known );
    io("xt/cpanfile")
      ->print( map qq[requires "$_";\n], uniqstr sort "PPI", @requires );
    printf "testing %d dependents, pre-installing %d modules\n",
      scalar @known, scalar uniqstr @requires;
    return;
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
