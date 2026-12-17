#!/usr/bin/perl

# PPI::Document tests

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 32 + ( $ENV{AUTHOR_TESTING} ? 1 : 0 );

use Cwd qw( getcwd );
use File::Spec::Functions qw( catfile );
use File::Temp qw( tempdir );
use PPI ();
use Helper 'safe_new';


#####################################################################
# Test a basic document

# Parse a simple document in all possible ways
NEW: {
	my $file  = catfile(qw{ t data 03_document test.dat  });
	ok( -f $file,  'Found test.dat' );

	my $doc1 = safe_new $file;

	# Test script
	my $script = <<'END_PERL';
#!/usr/bin/perl

# A simple test script

print "Hello World!\n";
END_PERL
	my $doc2 = safe_new \$script;

	my $doc3 = safe_new [
		"#!/usr/bin/perl",
		"",
		"# A simple test script",
		"",
		"print \"Hello World!\\n\";",
	];

	# Compare the three forms
	is_deeply( $doc1, $doc2, 'Stringref form matches file form' );
	is_deeply( $doc1, $doc3, 'Arrayref form matches file form'  );
}

# Repeat the above with a null document
NEW_EMPTY: {
	my $empty = catfile(qw{ t data 03_document empty.dat });
	ok( -f $empty, 'Found empty.dat' );

	my $doc1 = safe_new $empty;
	my $doc2 = safe_new \'';
	my $doc3 = safe_new [ ];

	# Compare the three forms
	is_deeply( $doc1, $doc2, 'Stringref form matches file form' );
	is_deeply( $doc1, $doc3, 'Arrayref form matches file form'  );

	# Make sure the null document round-trips
	my $string = $doc1->serialize;
	is( $string, '', '->serialize ok' );

	ok $doc1->location;
	ok $doc2->location;
	ok $doc3->location;
}

MISSING_FILE: {
	my $f   = "this_file_should_not_exist_12345.pl";
	my $doc = PPI::Document->new($f);
	is( $doc, undef, 'Document load returns undef for non-existent file' );
	like( PPI::Document->errstr,
		qr/Lexer failed: Tokenizer failed to open file: open\($f\) failed: / );
}

DOUBLE_REF: {
	ok !PPI::Document->new( \\"3" ), "double-referenced input fails";
}

REF_TO_ARRAY_REF: {
	is( PPI::Document->new( \["3"] ), undef, "reference to an array reference fails" );
	# Either error is fine, because the XS version of _SCALAR0 takes a reference
	# to a reference as a scalar reference, and the pure-Perl one doesn't
	like( PPI::Document->errstr,
		qr/Did not pass a string to PPI::Lexer::lex_source|Unknown object or reference was passed/ );
}

UNKNOWN_OBJECT_AFTER_FAILED_LOAD: {
	PPI::Document->new("this_file_should_not_exist_12345.pl");
	is( PPI::Document->new( bless {}, "Some::Object" ), undef, "an unknown object fails" );
	like( PPI::Document->errstr, qr/Unknown object or reference was passed to PPI::Document::new/ );
}

REF_TO_UNDEF: {
	is( PPI::Document->new( \undef ), undef, "reference to undef fails" );
	like( PPI::Document->errstr, qr/Did not pass a string to PPI::Lexer::lex_source/ );
}

FILE_NAMED_ZERO: {
	my $start_dir = getcwd;
	chdir tempdir( CLEANUP => 1 ) or die "could not enter the temp dir: $!";
	open my $fh, ">", "0" or die "could not create the file 0: $!";
	print $fh "1;\n";
	close $fh or die "could not write the file 0: $!";
	my $doc = PPI::Document->new("0");
	chdir $start_dir or die "could not return to $start_dir: $!";
	is( $doc && $doc->serialize, "1;\n", "a file named 0 can be loaded" );
}
