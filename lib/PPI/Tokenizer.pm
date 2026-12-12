package PPI::Tokenizer;

=pod

=head1 NAME

PPI::Tokenizer - The Perl Document Tokenizer

=head1 SYNOPSIS

  # Create a tokenizer for a file, array or string
  $Tokenizer = PPI::Tokenizer->new( 'filename.pl' );
  $Tokenizer = PPI::Tokenizer->new( \@lines       );
  $Tokenizer = PPI::Tokenizer->new( \$source      );
  
  # Return all the tokens for the document
  my $tokens = $Tokenizer->all_tokens;
  
  # Or we can use it as an iterator
  while ( my $Token = $Tokenizer->get_token ) {
  	print "Found token '$Token'\n";
  }
  
  # If we REALLY need to manually nudge the cursor, you
  # can do that to (The lexer needs this ability to do rollbacks)
  $is_incremented = $Tokenizer->increment_cursor;
  $is_decremented = $Tokenizer->decrement_cursor;

=head1 DESCRIPTION

PPI::Tokenizer is the class that provides Tokenizer objects for use in
breaking strings of Perl source code into Tokens.

By the time you are reading this, you probably need to know a little
about the difference between how perl parses Perl "code" and how PPI
parsers Perl "documents".

"perl" itself (the interpreter) uses a heavily modified lex specification
to specify its parsing logic, maintains several types of state as it
goes, and incrementally tokenizes, lexes AND EXECUTES at the same time.

In fact, it is provably impossible to use perl's parsing method without
simultaneously executing code. A formal mathematical proof has been
published demonstrating the method.

This is where the truism "Only perl can parse Perl" comes from.

PPI uses a completely different approach by abandoning the (impossible)
ability to parse Perl the same way that the interpreter does, and instead
parsing the source as a document, using a document structure independently
derived from the Perl documentation and approximating the perl interpreter
interpretation as closely as possible.

It was touch and go for a long time whether we could get it close enough,
but in the end it turned out that it could be done.

In this approach, the tokenizer C<PPI::Tokenizer> is implemented separately
from the lexer L<PPI::Lexer>.

The job of C<PPI::Tokenizer> is to take pure source as a string and break it
up into a stream/set of tokens, and contains most of the "black magic" used
in PPI. By comparison, the lexer implements a relatively straight forward
tree structure, and has an implementation that is uncomplicated (compared
to the insanity in the tokenizer at least).

The Tokenizer uses an immense amount of heuristics, guessing and cruft,
supported by a very B<VERY> flexible internal API, but fortunately it was
possible to largely encapsulate the black magic, so there is not a lot that
gets exposed to people using the C<PPI::Tokenizer> itself.

=head1 METHODS

Despite the incredible complexity, the Tokenizer itself only exposes a
relatively small number of methods, with most of the complexity implemented
in private methods.

=cut

# Make sure everything we need is loaded so
# we don't have to go and load all of PPI.
use strict;
use Params::Util    qw{_INSTANCE _SCALAR0 _ARRAY0};
use List::Util 1.33 ();
use PPI::Util       ();
use PPI::Element    ();
use PPI::Token      ();
use PPI::Exception  ();
use PPI::Exception::ParserRejection ();
use PPI::Document ();
use PPI::Singletons qw' %KEYWORDS %NO_OPERAND %OPERATOR %QUOTELIKE ';

our $VERSION = '1.293';

# The x operator cannot follow most Perl operators, implying that
# anything beginning with x following an operator is a word.
# These are the exceptions.
my %X_CAN_FOLLOW_OPERATOR = map { $_ => 1 } qw( -- ++ );

# The x operator cannot follow most structure elements, implying that
# anything beginning with x following a structure element is a word.
# These are the exceptions.
my %X_CAN_FOLLOW_STRUCTURE = map { $_ => 1 } qw( } ] \) );

# Something that looks like the x operator but follows a word
# is usually that word's argument.
# These are the exceptions.
# chop, chomp, dump are ambiguous because they can have either parms
# or no parms.
my %X_CAN_FOLLOW_WORD = map { $_ => 1 } qw(
		endgrent
		endhostent
		endnetent
		endprotoent
		endpwent
		endservent
		fork
		getgrent
		gethostent
		getlogin
		getnetent
		getppid
		getprotoent
		getpwent
		getservent
		setgrent
		setpwent
		time
		times
		wait
		wantarray
		__SUB__
);



#####################################################################
# Creation and Initialization

=pod

=head2 new $file | \@lines | \$source [, keep_line_endings => 1 ]

The main C<new> constructor creates a new Tokenizer object. These
objects can only be used once, to tokenize a single perl source file.

It takes as argument either a normal scalar containing source code,
a reference to a scalar containing source code, or a reference to an
ARRAY containing newline-terminated lines of source code.

By default every CR LF, CR CR LF and lone CR of the source is turned
into a LF before tokenizing.  With C<keep_line_endings> the source is
tokenized as it is: lines end at LF, and a CR is a character of the
line it is on -- inside a string, a comment or the C<__DATA__> section,
as perl reads it (a here-doc's terminator line may end in CR LF).

Returns a new C<PPI::Tokenizer> object on success, or throws a
L<PPI::Exception> exception on error.

=cut

sub new {
	my $class = ref($_[0]) || $_[0];

	# Create the empty tokenizer struct
	my $self = bless {
		# Source code
		source       => undef,
		source_bytes => undef,
		document     => undef,

		# Line buffer
		line         => undef,
		line_length  => undef,
		line_cursor  => undef,
		line_count   => 0,

		# Parse state
		token        => undef,
		class        => 'PPI::Token::BOM',
		zone         => 'PPI::Token::Whitespace',
		feature_set  => undef,
		in_include   => undef, # inside a use or no statement
		line_resume  => undef, # where a paused line continues

		# Output token buffer
		tokens       => [],
		token_cursor => 0,
		token_eof    => 0,

		# Perl 6 blocks
		perl6        => [],
	}, $class;

	if ( ! ref $_[1] ) {
		my $source = PPI::Util::_slurp($_[1]);
		PPI::Exception->throw("Tokenizer failed to open file: $source")
		  if not ref $source;
		$self->{source} = $$source;

	} elsif ( _SCALAR0($_[1]) ) {
		PPI::Exception->throw("Did not pass a string: ${$_[1]}")
			if _SCALAR0( $self->{source} = ${$_[1]} );

	} elsif ( _ARRAY0($_[1]) ) {
		$self->{source} = join '', map "$_\n", @{$_[1]};

	} else {
		# We don't support whatever this is
		PPI::Exception->throw(ref($_[1]) . " is not supported as a source provider");
	}

	# We can't handle a null string
	$self->{source_bytes} = length $self->{source};
	if ( $self->{source_bytes} ) {
		# Split on local newlines -- or, with keep_line_endings, take the
		# source as it is: lines end at LF, and a CR stays a character
		# of the line it is on, as for perl
		my %args = @_[ 2 .. $#_ ];
		$self->{source} =~ s/(?:\015{1,2}\012|\015|\012)/\n/g
			if !$args{keep_line_endings};
		$self->{source} = [ split /(?<=\n)/, $self->{source} ];

	} else {
		$self->{source} = [ ];
	}

	### EVIL
	# I'm explaining this earlier than I should so you can understand
	# why I'm about to do something that looks very strange. There's
	# a problem with the Tokenizer, in that tokens tend to change
	# classes as each letter is added, but they don't get allocated
	# their definite final class until the "end" of the token, the
	# detection of which occurs in about a hundred different places,
	# all through various crufty code (that triples the speed).
	#
	# However, in general, this does not apply to tokens in which a
	# whitespace character is valid, such as comments, whitespace and
	# big strings.
	#
	# So what we do is add a space to the end of the source. This
	# triggers normal "end of token" functionality for all cases. Then,
	# once the tokenizer hits end of file, it examines the last token to
	# manually either remove the ' ' token, or chop it off the end of
	# a longer one in which the space would be valid.
	if ( List::Util::any { /^__(?:DATA|END)__\s*$/ } @{$self->{source}} ) {
		$self->{source_eof_chop} = '';
	} elsif ( ! defined $self->{source}->[0] ) {
		$self->{source_eof_chop} = '';
	} elsif ( $self->{source}->[-1] =~ /\s$/ ) {
		$self->{source_eof_chop} = '';
	} else {
		$self->{source_eof_chop} = 1;
		$self->{source}->[-1] .= ' ';
	}

	$self;
}

sub _document {
	my $self = shift;
	return @_ ? $self->{document} = shift : $self->{document};
}





#####################################################################
# Main Public Methods

=pod

=head2 get_token

When using the PPI::Tokenizer object as an iterator, the C<get_token>
method is the primary method that is used. It increments the cursor
and returns the next Token in the output array.

The actual parsing of the file is done only as-needed, and a line at
a time. When C<get_token> hits the end of the token array, it will
cause the parser to pull in the next line and parse it, continuing
as needed until there are more tokens on the output array that
get_token can then return.

This means that a number of Tokenizer objects can be created, and
won't consume significant CPU until you actually begin to pull tokens
from it.

Return a L<PPI::Token> object on success, C<0> if the Tokenizer had
reached the end of the file, or C<undef> on error.

=cut

sub get_token {
	my $self = shift;

	# Shortcut for EOF
	if ( $self->{token_eof}
	 and $self->{token_cursor} > scalar @{$self->{tokens}}
	) {
		return 0;
	}

	# Return the next token if we can
	if ( my $token = $self->{tokens}->[ $self->{token_cursor} ] ) {
		$self->{token_cursor}++;
		return $token;
	}

	my $line_rv;

	# Catch exceptions and return undef, so that we
	# can start to convert code to exception-based code.
	my $rv = eval {
		# No token, we need to get some more
		while ( $line_rv = $self->_process_next_line ) {
			# If there is something in the buffer, return it
			# The defined() prevents a ton of calls to PPI::Util::TRUE
			if ( defined( my $token = $self->{tokens}->[ $self->{token_cursor} ] ) ) {
				$self->{token_cursor}++;
				return $token;
			}
		}
		return undef;
	};
	if ( $@ ) {
		if ( _INSTANCE($@, 'PPI::Exception') ) {
			$@->throw;
		} else {
			my $errstr = $@;
			$errstr =~ s/^(.*) at line .+$/$1/;
			PPI::Exception->throw( $errstr );
		}
	} elsif ( $rv ) {
		return $rv;
	}

	if ( defined $line_rv ) {
		# End of file, but we can still return things from the buffer
		if ( my $token = $self->{tokens}->[ $self->{token_cursor} ] ) {
			$self->{token_cursor}++;
			return $token;
		}

		# Set our token end of file flag
		$self->{token_eof} = 1;
		return 0;
	}

	# Error, pass it up to our caller
	undef;
}

=pod

=head2 all_tokens

When not being used as an iterator, the C<all_tokens> method tells
the Tokenizer to parse the entire file and return all of the tokens
in a single ARRAY reference.

It should be noted that C<all_tokens> does B<NOT> interfere with the
use of the Tokenizer object as an iterator (does not modify the token
cursor) and use of the two different mechanisms can be mixed safely.

Returns a reference to an ARRAY of L<PPI::Token> objects on success
or throws an exception on error.

=cut

sub all_tokens {
	my $self = shift;

	# Catch exceptions and return undef, so that we
	# can start to convert code to exception-based code.
	my $ok = eval {
		# Process lines until we get EOF
		unless ( $self->{token_eof} ) {
			my $rv;
			while ( $rv = $self->_process_next_line ) {}
			unless ( defined $rv ) {
				PPI::Exception->throw("Error while processing source");
			}

			# Clean up the end of the tokenizer
			$self->_clean_eof;
		}
		1;
	};
	if ( !$ok ) {
		my $errstr = $@;
		$errstr =~ s/^(.*) at line .+$/$1/;
		PPI::Exception->throw( $errstr );
	}

	# End of file, return a copy of the token array.
	return [ @{$self->{tokens}} ];
}

=pod

=head2 increment_cursor

Although exposed as a public method, C<increment_cursor> is implemented
for expert use only, when writing lexers or other components that work
directly on token streams.

It manually increments the token cursor forward through the file, in effect
"skipping" the next token.

Return true if the cursor is incremented, C<0> if already at the end of
the file, or C<undef> on error.

=cut

sub increment_cursor {
	# Do this via the get_token method, which makes sure there
	# is actually a token there to move to.
	$_[0]->get_token and 1;
}

=pod

=head2 decrement_cursor

Although exposed as a public method, C<decrement_cursor> is implemented
for expert use only, when writing lexers or other components that work
directly on token streams.

It manually decrements the token cursor backwards through the file, in
effect "rolling back" the token stream. And indeed that is what it is
primarily intended for, when the component that is consuming the token
stream needs to implement some sort of "roll back" feature in its use
of the token stream.

Return true if the cursor is decremented, C<0> if already at the
beginning of the file, or C<undef> on error.

=cut

sub decrement_cursor {
	my $self = shift;

	# Check for the beginning of the file
	return 0 unless $self->{token_cursor};

	# Decrement the token cursor
	$self->{token_eof} = 0;
	--$self->{token_cursor};
}





#####################################################################
# Working With Source

# Fetches the next line from the input line buffer
# Returns undef at EOF.
sub _get_line {
	my $self = shift;
	return undef unless $self->{source}; # EOF hit previously

	# Pull off the next line
	my $line = shift @{$self->{source}};

	# Flag EOF if we hit it
	$self->{source} = undef unless defined $line;

	# Return the line (or EOF flag)
	return $line; # string or undef
}

# Fetches the next line, ready to process
# Returns 1 on success
# Returns 0 on EOF
sub _fill_line {
	my $self   = shift;
	my $inscan = shift;

	# Get the next line
	my $line = $self->_get_line;
	unless ( defined $line ) {
		# End of file
		unless ( $inscan ) {
			delete $self->{line};
			delete $self->{line_cursor};
			delete $self->{line_length};
			return 0;
		}

		# In the scan version, just set the cursor to the end
		# of the line, and the rest should just cascade out.
		$self->{line_cursor} = $self->{line_length};
		return 0;
	}

	# Populate the appropriate variables
	$self->{line}        = $line;
	$self->{line_cursor} = -1;
	$self->{line_length} = length $line;
	$self->{line_count}++;

	1;
}

# Get the current character
sub _char {
	my $self = shift;
	substr( $self->{line}, $self->{line_cursor}, 1 );
}





####################################################################
# Per line processing methods

# Processes the next line
# Returns 1 on success completion
# Returns 0 if EOF
# Returns undef on error
sub _process_next_line {
	my $self = shift;
	return $self->_resume_line if defined $self->{line_resume};

	# Fill the line buffer
	my $rv;
	unless ( $rv = $self->_fill_line ) {
		return undef unless defined $rv;

		# End of file, finalize last token
		$self->_finalize_token;
		return 0;
	}

	# Run the __TOKENIZER__on_line_start
	$rv = $self->{class}->__TOKENIZER__on_line_start( $self );
	unless ( $rv ) {
		# If there are no more source lines, then clean up
		if ( ref $self->{source} eq 'ARRAY' and ! @{$self->{source}} ) {
			$self->_clean_eof;
		}

		# Defined but false means next line
		return 1 if defined $rv;
		PPI::Exception->throw("Error at line $self->{line_count}");
	}

	return $self->_process_line_chars;
}

sub _resume_line {
	my $self = shift;
	$self->{line_cursor} = $self->{line_resume};
	$self->{line_resume} = undef;
	return $self->_process_line_chars;
}

sub _process_line_chars {
	my $self = shift;

	# If we can't deal with the entire line, process char by char
	my $rv;
	while ( $rv = $self->_process_next_char ) {}
	unless ( defined $rv ) {
		PPI::Exception->throw("Error at line $self->{line_count}, character $self->{line_cursor}");
	}

	# The rest of a paused line comes with the next call
	return 1 if defined $self->{line_resume};

	# Trigger any action that needs to happen at the end of a line
	$self->{class}->__TOKENIZER__on_line_end( $self );

	# If there are no more source lines, then clean up
	unless ( ref($self->{source}) eq 'ARRAY' and @{$self->{source}} ) {
		return $self->_clean_eof;
	}

	return 1;
}

# The current character is the ; ending a use or no statement. If code
# follows on the same line, pause the line after the ;, so that the Lexer
# can apply the statement's feature changes (through _features) before that
# code is tokenized. Returns 0 as the ; is handled, like
# __TOKENIZER__commit and __TOKENIZER__on_char do.
sub _end_include {
	my $self = shift;
	$self->{in_include} = undef;
	return 0 if substr( $self->{line}, $self->{line_cursor} + 1 )    #
	  =~ /^\s*$/;
	$self->{line_resume} = $self->{line_cursor};
	$self->{line_cursor} = $self->{line_length};
	return 0;
}





#####################################################################
# Per-character processing methods

# Process on a per-character basis.
# Note that due the high number of times this gets
# called, it has been fairly heavily in-lined, so the code
# might look a bit ugly and duplicated.
sub _process_next_char {
	my $self = shift;

	### FIXME - This checks for a screwed up condition that triggers
	###         several warnings, amongst other things.
	if ( ! defined $self->{line_cursor} or ! defined $self->{line_length} ) {
		# $DB::single = 1;
		return undef;
	}

    $self->{line_cursor}++;
    return 0 if $self->_at_line_end;

	# Pass control to the token class
	my $result;
	unless ( $result = $self->{class}->__TOKENIZER__on_char( $self ) ) {
		# undef is error. 0 is "Did stuff ourself, you don't have to do anything"
		return defined $result ? 1 : undef;
	}

	# We will need the value of the current character
	my $char = substr( $self->{line}, $self->{line_cursor}, 1 );
	if ( $result eq '1' ) {
		# If __TOKENIZER__on_char returns 1, it is signaling that it thinks that
		# the character is part of it.

		# Add the character
		if ( defined $self->{token} ) {
			$self->{token}->{content} .= $char;
		} else {
			defined($self->{token} = $self->{class}->new($char)) or return undef;
		}

		return 1;
	}

	# We have been provided with the name of a class
	if ( $self->{class} ne "PPI::Token::$result" ) {
		# New class
		$self->_new_token( $result, $char );
	} elsif ( defined $self->{token} ) {
		# Same class as current
		$self->{token}->{content} .= $char;
	} else {
		# Same class, but no current
		defined($self->{token} = $self->{class}->new($char)) or return undef;
	}

	1;
}

sub _at_line_end {
    my ($self) = @_;
    return $self->{line_cursor} >= $self->{line_length};
}





#####################################################################
# Altering Tokens in Tokenizer

# Finish the end of a token.
# Returns the resulting parse class as a convenience.
sub _finalize_token {
	my $self = shift;
	return $self->{class} unless defined $self->{token};

	# Add the token to the token buffer
	push @{ $self->{tokens} }, $self->{token};
	$self->_lexical_sub_scope( $self->{token} ) if $self->{lexical_subs};
	$self->{token} = undef;

	# Return the parse class to that of the zone we are in
	$self->{class} = $self->{zone};
}

# Creates a new token and sets it in the tokenizer
# The defined() in here prevent a ton of calls to PPI::Util::TRUE
sub _new_token {
	my $self = shift;
	# throw PPI::Exception() unless @_;
	my $class = substr( $_[0], 0, 12 ) eq 'PPI::Token::'
		? shift : 'PPI::Token::' . shift;

	# Finalize any existing token
	$self->_finalize_token if defined $self->{token};

	# Create the new token and update the parse class
	defined($self->{token} = $class->new($_[0])) or PPI::Exception->throw;
	$self->{class} = $class;

	1;
}

# At the end of the file, we need to clean up the results of the erroneous
# space that we inserted at the beginning of the process.
sub _clean_eof {
	my $self = shift;

	# Finish any partially completed token
	$self->_finalize_token if $self->{token};

	# Find the last token, and if it has no content, kill it.
	# There appears to be some evidence that such "null tokens" are
	# somehow getting created accidentally.
	my $last_token = $self->{tokens}->[ -1 ];
	unless ( length $last_token->{content} ) {
		pop @{$self->{tokens}};
	}

	# Now, if the last character of the last token is a space we added,
	# chop it off, deleting the token if there's nothing else left.
	if ( $self->{source_eof_chop} ) {
		$last_token = $self->{tokens}->[ -1 ];
		$last_token->{content} =~ s/ $//;
		unless ( length $last_token->{content} ) {
			# Popping token
			pop @{$self->{tokens}};
		}

		# The hack involving adding an extra space is now reversed, and
		# now nobody will ever know. The perfect crime!
		$self->{source_eof_chop} = '';
	}

	1;
}





#####################################################################
# Utility Methods

# Context
sub _last_token {
	$_[0]->{tokens}->[-1];
}

sub _last_significant_token {
	my $self   = shift;
	my $cursor = $#{ $self->{tokens} };
	while ( $cursor >= 0 ) {
		my $token = $self->{tokens}->[$cursor--];
		return $token if $token->significant;
	}
	return;
}

# Get an array ref of previous significant tokens.
# Like _last_significant_token except it gets more than just one token
# Returns array with 0 to x entries
sub _previous_significant_tokens {
	my $self   = shift;
	my $count  = shift || 1;
	my $cursor = $#{ $self->{tokens} };

	my @tokens;
	while ( $cursor >= 0 ) {
		my $token = $self->{tokens}->[$cursor--];
		next if not $token->significant;
		push @tokens, $token;
		last if @tokens >= $count;
	}

	return @tokens;
}

my %OBVIOUS_CLASS = (
	'PPI::Token::Symbol'              => 'operator',
	'PPI::Token::Magic'               => 'operator',
	'PPI::Token::Number'              => 'operator',
	'PPI::Token::ArrayIndex'          => 'operator',
	'PPI::Token::Quote::Double'       => 'operator',
	'PPI::Token::Quote::Interpolate'  => 'operator',
	'PPI::Token::Quote::Literal'      => 'operator',
	'PPI::Token::Quote::Single'       => 'operator',
	'PPI::Token::QuoteLike::Backtick' => 'operator',
	'PPI::Token::QuoteLike::Command'  => 'operator',
	'PPI::Token::QuoteLike::Readline' => 'operator',
	'PPI::Token::QuoteLike::Regexp'   => 'operator',
	'PPI::Token::QuoteLike::Words'    => 'operator',
	'PPI::Token::Regexp::Match'       => 'operator',
	'PPI::Token::Regexp::Substitute'  => 'operator',
	'PPI::Token::Regexp::Transliterate' => 'operator',
	'PPI::Token::HereDoc'             => 'operator',
	# a cast -- \ or a sigil before a { or a $ -- takes a term (\%12)
	'PPI::Token::Cast'                => 'operand',
);

my %OBVIOUS_CONTENT = (
	'(' => 'operand',
	'{' => 'operand',
	'[' => 'operand',
	';' => 'operand',
	'}' => 'operator',
	')' => 'operator',
	']' => 'operator',
);


my %USUALLY_FORCES = map { $_ => 1 } qw( sub package use no );
my %POSTFIX = map { $_ => 1 } qw( ++ -- );

# Try to determine operator/operand context, if possible.
# Returns "operator", "operand", or "" if unknown.
sub _opcontext {
	my $self   = shift;
	my @tokens = $self->_previous_significant_tokens(1);
	my $p0     = $tokens[0];
	return '' if not $p0;
	my $c0     = ref $p0;

	# Map the obvious cases
	return $OBVIOUS_CLASS{$c0}   if defined $OBVIOUS_CLASS{$c0};
	return 'operand' if $p0->isa('PPI::Token::Format');   # a statement starts after it
	return 'operator' if $p0->isa('PPI::Token::Number');   # Float, Exp, Hex, Octal, Binary too
	return $OBVIOUS_CONTENT{$p0} if defined $OBVIOUS_CONTENT{$p0};

	# A method name and a postfix ++ or -- end a term too (_ends_term_at)
	my $cursor = $#{ $self->{tokens} };
	$cursor-- while $cursor >= 0 and !$self->{tokens}->[$cursor]->significant;
	if ( $p0->isa('PPI::Token::Word') or $POSTFIX{ $p0->content } ) {
		return 'operator' if $self->_ends_term_at($cursor);
	}

	# Most of the time after an operator, we are an operand
	return 'operand' if $p0->isa('PPI::Token::Operator');

	# If there's NOTHING, it's operand
	return 'operand' if $p0->content eq '';

	# Otherwise, we don't know
	return ''
}

# In `print $fh %h` (or *STDOUT, or .5) the $fh is a filehandle, not a
# term, and what follows starts the list.  perl tells the two apart by the
# whitespace: there is some before the next character and none after it
# (`print $fh % 2` and `print $fh%2` are a modulo).  True when the tokenizer
# stands in that slot: the previous significant token is a $scalar right
# after print, printf, say, exec, system or sort, and whitespace separates it
# from the current token.  sort's comparator is the same slot (sort SUBREF
# LIST: toke.c's case '$' has one rule for every list operator that takes an
# indirect object), so `sort $by -1, 0` sorts -1 and 0 by $by.
my %FILEHANDLE_LISTOP = map { $_ => 1 } qw( print printf say exec system sort );

sub _after_scalar_filehandle {
	my $self = shift;
	my ( $prev, $op ) = $self->_previous_significant_tokens(2);
	return '' if !$prev or !$prev->isa('PPI::Token::Symbol') or $prev->content !~ /^\$/;
	# The whitespace is the last token, or, when a Whitespace token is still
	# being built (the tokenizer deciding what starts after it), that one.
	my $last = ( $self->{token} and $self->{token}->isa('PPI::Token::Whitespace') )
		? $self->{token} : $self->_last_token;
	return '' if !$last or !$last->isa('PPI::Token::Whitespace');
	return $op && $op->isa('PPI::Token::Word') && $FILEHANDLE_LISTOP{ $op->content };
}

# After a TERM perl expects an operator (toke.c: PL_expect == XOPERATOR).
# _ends_term_at says whether the significant token at index $cursor of the
# token list ends a term, including the three cases the class and content
# tables of _opcontext cannot see:
#
#   * a method name -- a Word right after -> ($o->w * 2, $o->name . 2);
#   * a builtin that takes no operand (time . 2, wait - 1);
#   * a postfix ++ or -- ($i++ * 2), which is the one that itself follows a
#     term; the prefix spelling (++$i) opens a term instead;
#   * the } of a subscript or of a dereference block ($h{a} * 2,
#     @{$r} * 2), told from a block's } by what comes before its { (see
#     _curly_kind).  The } of a block does not end a term.
sub _ends_term_at {
	my ( $self, $cursor ) = @_;
	my $tokens = $self->{tokens};
	return '' if $cursor < 0;
	my $token = $tokens->[$cursor];
	if ( $token->isa('PPI::Token::Word') ) {
		return 1 if $NO_OPERAND{ $token->content };
		my ( $prev ) = $self->_significant_before($cursor);
		return $prev && $prev->isa('PPI::Token::Operator') && $prev->content eq '->';
	}
	if ( $token->isa('PPI::Token::Operator') ) {
		return '' if !$POSTFIX{ $token->content };
		my ( $prev, $at ) = $self->_significant_before($cursor);
		return $prev && $self->_ends_term_at($at);
	}
	if ( $token->isa('PPI::Token::Structure') ) {
		my $c = $token->content;
		return 1 if $c eq ')' or $c eq ']';
		return '' if $c ne '}';
		my $kind = $self->_curly_kind($cursor);
		return $kind && ( $kind eq 'subscript' or $kind eq 'deref' or $kind eq 'value' );
	}
	return 1 if ( $OBVIOUS_CLASS{ ref $token } || '' ) eq 'operator' or $token->isa('PPI::Token::Number');
	return '';
}

# The significant token before index $cursor, and its index.
sub _significant_before {
	my ( $self, $cursor ) = @_;
	my $tokens = $self->{tokens};
	while ( --$cursor >= 0 ) {
		return ( $tokens->[$cursor], $cursor ) if $tokens->[$cursor]->significant;
	}
	return ( undef, -1 );
}

# What the } at index $cursor closes, from the token before its matching {:
#   'subscript'  after a Symbol, a ->, or another subscript's } or ]  ($h{a}, $r->{a}{b})
#   'deref'      after a Cast                                         (@{$r}, ${$x})
#   'value'      after do or eval, whose block yields a value         (do { 1 })
#   'block'      anything else, and a { that opens the document (perl reads
#                a { at the start of a statement as a block)
#   undef        no matching { (an unbalanced })
sub _curly_kind {
	my ( $self, $cursor ) = @_;
	$cursor = $self->_matching_curly($cursor);
	return if $cursor < 0;
	my ( $prev, $at ) = $self->_significant_before($cursor);
	return 'block' if !$prev;
	return 'subscript' if $prev->isa('PPI::Token::Symbol');
	my $content = $prev->content;
	return 'subscript' if $content eq '->' or $content eq ']';
	if ( $content eq '}' ) {
		# A chained subscript ($h{a}{b}, @{$r}{qw(a b)}) follows the } of a
		# subscript or a dereference; after a block's } a { opens the next
		# block (a bare block after an if, sub or bare block).
		my $before = $self->_curly_kind($at);
		return ( $before and ( $before eq 'subscript' or $before eq 'deref' ) ) ? 'subscript' : 'block';
	}
	return 'deref' if $prev->isa('PPI::Token::Cast');
	return 'value' if $prev->isa('PPI::Token::Word') and ( $content eq 'do' or $content eq 'eval' );
	return 'block';
}

# The index of the { that the } at index $cursor closes, or -1.
sub _matching_curly {
	my ( $self, $cursor ) = @_;
	my $tokens = $self->{tokens};
	my $depth  = 1;
	while ( --$cursor >= 0 ) {
		my $token = $tokens->[$cursor];
		next if !$token->isa('PPI::Token::Structure');
		$depth++ if $token->content eq '}';
		$depth-- if $token->content eq '{';
		last if !$depth;
	}
	return $cursor;
}

# A - starts a term although the token before it would end one (perl reads
# it in term position, toke.c's XTERM) in two places:
#   * the filehandle slot of print $fh LIST (_after_scalar_filehandle), when
#     neither whitespace nor = nor > follows the -: print $fh -1 and
#     print $fh -e $f print to $fh; print $fh - 1 subtracts;
#   * after the } of a block that ends a statement or takes a list
#     (_after_statement_block): BEGIN { 1 } -e $f, sort { ... } -1, 2.
sub _minus_starts_term {
	my $self = shift;
	if ( $self->_after_scalar_filehandle ) {
		my $next = substr $self->{line}, $self->{line_cursor} + 1, 1;
		return $next ne '' && $next !~ /[\s=>]/;
	}
	return $self->_after_statement_block;
}

# True when the previous significant token is the } of a block after which
# perl expects a term: a block that opens a statement (its { follows
# nothing, a ; or a }, or a label) or a block that follows a word, as after
# BEGIN, END, sort, map, grep or print.  After sub the block is an
# anonymous sub and after return an anonymous hash, both terms; a { after
# an operator or a ( opens an anonymous hash too (_curly_kind says 'block'
# for all of these, so they are told apart here).
sub _after_statement_block {
	my $self   = shift;
	my $tokens = $self->{tokens};
	my $cursor = $#$tokens;
	$cursor-- while $cursor >= 0 and !$tokens->[$cursor]->significant;
	return '' if $cursor < 0;
	my $close = $tokens->[$cursor];
	return '' if !$close->isa('PPI::Token::Structure') or $close->content ne '}';
	my $kind = $self->_curly_kind($cursor);
	return '' if !$kind or $kind ne 'block';
	my ( $prev, $at ) = $self->_before_sub_decorations(
		$self->_significant_before( $self->_matching_curly($cursor) ) );
	return 1 if !$prev or $prev->isa('PPI::Token::Label')
		or $prev->isa('PPI::Token::Format');
	my $content = $prev->content;
	return 1 if $prev->isa('PPI::Token::Structure') and ( $content eq ';' or $content eq '}' );
	return $self->_paren_heads_statement_block($at)
		if $prev->isa('PPI::Token::Structure') and $content eq ')';
	return $prev->isa('PPI::Token::Word') && $content ne 'sub' && $content ne 'return';
}

# The token before the { of a sub's body may be its prototype or its
# attributes (sub f ($) { }, sub f :lvalue { }); step back over them to the
# sub's NAME (a definition, after which a statement starts) or to sub itself
# (an anonymous sub, a term).  Takes and returns ( token, index ).
sub _before_sub_decorations {
	my ( $self, $prev, $at ) = @_;
	my $attr = '';
	while ( $prev ) {
		if ( $prev->isa('PPI::Token::Attribute') ) {
			$attr = 1;
		} elsif ( $attr and $prev->isa('PPI::Token::Operator') and $prev->content eq ':' ) {
			$attr = '';
		} elsif ( !$prev->isa('PPI::Token::Prototype') ) {
			last;
		}
		( $prev, $at ) = $self->_significant_before($at);
	}
	return ( $prev, $at );
}

# True when the ) at index $cursor closes the condition of a compound
# statement (if, elsif, unless, while, until, for, foreach -- also with a
# loop variable) or the signature of a named sub, so the { after it opens a
# block after which a statement starts (toke.c: an XBLOCK pushes XSTATE).
my %PAREN_BLOCK_WORD = map { $_ => 1 } qw( if elsif unless while until for foreach );
my %LOOP_VARIABLE_DECL = map { $_ => 1 } qw( my our state );

sub _paren_heads_statement_block {
	my ( $self, $cursor ) = @_;
	my $tokens = $self->{tokens};
	my $depth  = 1;
	while ( --$cursor >= 0 ) {
		my $token = $tokens->[$cursor];
		next if !$token->isa('PPI::Token::Structure');
		$depth++ if $token->content eq ')';
		$depth-- if $token->content eq '(';
		last if !$depth;
	}
	return '' if $cursor < 0;
	my ( $prev, $at ) = $self->_before_sub_decorations( $self->_significant_before($cursor) );
	return '' if !$prev;
	if ( $prev->isa('PPI::Token::Symbol') ) {
		( $prev, $at ) = $self->_significant_before($at);
		( $prev, $at ) = $self->_significant_before($at)
			if $prev and $prev->isa('PPI::Token::Word') and $LOOP_VARIABLE_DECL{ $prev->content };
		return $prev && $prev->isa('PPI::Token::Word')
			&& ( $prev->content eq 'for' or $prev->content eq 'foreach' );
	}
	return '' if !$prev->isa('PPI::Token::Word');
	return 1 if $PAREN_BLOCK_WORD{ $prev->content };
	my ( $sub ) = $self->_significant_before($at);
	return $sub && $sub->isa('PPI::Token::Word') && $sub->content eq 'sub'
		&& $prev->content ne 'sub';
}

# True where a * can only open a glob name: at the start of the document,
# where the operator context says an operand follows, or after local or
# return, which take a term.
my %GLOB_AFTER_WORD = map { $_ => 1 } qw( local return );

sub _glob_name_expected {
	my $self = shift;
	my ( $prev ) = $self->_previous_significant_tokens(1);
	return 1 if !$prev;
	return 1 if $prev->isa('PPI::Token::Word') and $GLOB_AFTER_WORD{ $prev->content };
	return $self->_opcontext eq 'operand';
}

# True when the signatures feature is on AND the tokenizer stands inside a
# signature: the innermost open bracket before the current token is a ( that
# follows sub (an anonymous sub) or sub NAME, with any attributes between.
# Only there is a $, @ or % before ) , or = a nameless parameter; anywhere
# else $) $, $= are the magic variables.  The scan is bounded: it stops at
# the first unmatched opener, or at a ; outside brackets.
sub _in_signature {
	my $self = shift;
	return '' if !$self->_current_token_has_signatures_active;
	my $tokens = $self->{tokens};
	my $depth  = 0;
	my $cursor = $#$tokens;
	for ( ; $cursor >= 0; $cursor-- ) {
		my $token = $tokens->[$cursor];
		next if !$token->isa('PPI::Token::Structure');
		my $c = $token->content;
		if ( $c eq ')' or $c eq ']' or $c eq '}' ) {
			$depth++;
			next;
		}
		return '' if $c eq ';' and !$depth;
		next if $c eq ';';
		if ( $depth ) {
			$depth--;
			next;
		}
		return '' if $c ne '(';
		last;
	}
	return '' if $cursor < 0;
	my ( $prev, $at ) = $self->_significant_before($cursor);
	while ( $prev and ( $prev->isa('PPI::Token::Attribute')
		or ( $prev->isa('PPI::Token::Operator') and $prev->content eq ':' ) ) ) {
		( $prev, $at ) = $self->_significant_before($at);
	}
	return '' if !$prev or !$prev->isa('PPI::Token::Word');
	return 1 if $prev->content eq 'sub';
	( $prev ) = $self->_significant_before($at);
	return $prev && $prev->isa('PPI::Token::Word') && $prev->content eq 'sub';
}

# True when the previous significant token ends the variable or list of a
# declaration -- my $x, our ($p, $q), state @s -- where a colon introduces
# the declaration's attributes (my $x : shared).
my %DECLARATOR = map { $_ => 1 } qw( my our state );

sub _after_declared_variables {
	my $self   = shift;
	my $tokens = $self->{tokens};
	my $cursor = $#$tokens;
	$cursor-- while $cursor >= 0 and !$tokens->[$cursor]->significant;
	return '' if $cursor < 0;
	my $last = $tokens->[$cursor];
	if ( $last->isa('PPI::Token::Structure') and $last->content eq ')' ) {
		my $depth = 1;
		while ( --$cursor >= 0 ) {
			my $token = $tokens->[$cursor];
			next if !$token->isa('PPI::Token::Structure');
			$depth++ if $token->content eq ')';
			$depth-- if $token->content eq '(';
			last if !$depth;
		}
		return '' if $cursor < 0;
	}
	elsif ( !$last->isa('PPI::Token::Symbol') ) {
		return '';
	}
	my ( $prev, $at ) = $self->_significant_before($cursor);
	return '' if !$prev or !$prev->isa('PPI::Token::Word');
	return 1 if $DECLARATOR{ $prev->content };

	# A typed declaration -- my Dog $spot : shared -- has the class name
	# between the declarator and the variable.
	( $prev ) = $self->_significant_before($at);
	return $prev && $prev->isa('PPI::Token::Word') && $DECLARATOR{ $prev->content };
}

# A word followed by a colon is a LABEL only where a statement starts (perl
# reads a label only when it expects a statement, toke.c's XSTATE): at the
# start of the document, after a ; or a { or a block's }, or after another
# label.  Elsewhere -- (sub :lvalue { }), a ? : -- it is a word and the colon
# an operator.
sub _label_position {
	my ( $self, $prev ) = @_;
	return 1 if !$prev or $prev->isa('PPI::Token::Label')
		or $prev->isa('PPI::Token::Format');
	return '' if !$prev->isa('PPI::Token::Structure');
	my $c = $prev->content;
	return 1 if $c eq ';' or $c eq '{';
	return '' if $c ne '}';
	my $cursor = $#{ $self->{tokens} };
	$cursor-- while $cursor >= 0 and !$self->{tokens}->[$cursor]->significant;
	my $kind = $self->_curly_kind($cursor);
	return !$kind || $kind eq 'block';
}

# A format declaration, format NAME = alone on its line where a statement
# starts: perl reads the lines after it as the format's picture and
# argument lines, up to a line holding a lone . (toke.c scan_formline).
# Called by PPI::Token::Word with the cursor after the word format.  When
# the rest of the line is such a header, it makes the tokens of the line
# itself -- the name may be spelled in ways a word cannot, 'one or ::two --
# and the next line starts the PPI::Token::Format body; it returns 0, the
# line is done.  Otherwise it returns undef and touches nothing.
sub _format_declaration {
	my $t = shift;
	my ( $prev ) = $t->_previous_significant_tokens(1);
	return undef unless $t->_label_position($prev);
	my $rest = substr $t->{line}, $t->{line_cursor};
	return undef unless $rest =~ /^(?:(\s+)([^\s=][^=\n]*?))?([ \t]*)=([ \t]*\r?\n?)\z/;
	my @parts = ( [ Whitespace => $1 ], [ Word => $2 ], [ Whitespace => $3 ],
	              [ Operator => '=' ], [ Whitespace => $4 ] );
	$t->_new_token( 'Word', 'format' );
	for my $part ( @parts ) {
		$t->_new_token( @$part ) if defined $part->[1] and length $part->[1];
	}
	$t->_finalize_token;
	$t->{line_cursor} = $t->{line_length};
	$t->{format_pending} = 1;
	return 0;
}

# True when the token before the current one ends a term (_ends_term_at),
# except in the scalar-filehandle slot of print $fh LIST, where the next
# token starts the list (_after_scalar_filehandle).
sub _after_term {
	my $self = shift;
	return '' if $self->_after_scalar_filehandle;
	my $cursor = $#{ $self->{tokens} };
	$cursor-- while $cursor >= 0 and !$self->{tokens}->[$cursor]->significant;
	return $self->_ends_term_at($cursor);
}

# Is a TERM expected where the tokenizer now stands (toke.c: PL_expect is
# not XOPERATOR)?  Only what is known counts: after an operator, an opening
# bracket or a ; (_opcontext), after a block's } (_after_term), at the start
# of the document, and after a builtin that takes an operand (print, sort,
# return, ...).  After a match, a method name or a user's word it cannot
# say -- a declared sub is a list operator, an undeclared bareword a term --
# and the answer is no.
sub _term_expected {
	my $self = shift;
	my ( $prev, $prevprev ) = $self->_previous_significant_tokens(2);
	return 1 if !$prev;
	return 1 if $self->_opcontext eq 'operand';
	# A block's } does not end a term (map { $_ } ~~$y); a subscript's does
	return !$self->_after_term if $prev->isa('PPI::Token::Structure') and $prev->content eq '}';
	return 1 if $self->_after_use_module;
	return '' if !$prev->isa('PPI::Token::Word');
	return '' if $prevprev and $prevprev->isa('PPI::Token::Operator') and $prevprev->content eq '->';
	my $word = $prev->content;
	$word =~ s/^CORE:://;
	# A word spelled like an operator or a quote-like operator -- x, lt,
	# s, y -- is a user's sub where PPI makes it a Word (toke.c: in
	# term position KEY_x goes to just_a_word)
	return '' if $OPERATOR{$word} or $QUOTELIKE{$word};
	return $KEYWORDS{$word} && !$NO_OPERAND{$word};
}

# After the module name of a use or no statement, and after the version
# that may follow it (use Mod 1.2), perl expects a term: the import list
# (toke.c S_tokenize_use sets PL_expect to XTERM before it forces the name
# and the version), so use List::Util <max sum> imports max and sum.
sub _after_use_module {
	my $self = shift;
	my @prev = $self->_previous_significant_tokens(4);
	shift @prev if @prev and $prev[0]->isa('PPI::Token::Number');
	my ( $module, $use, $before ) = @prev;
	return '' if !$use or !$module->isa('PPI::Token::Word') or !$use->isa('PPI::Token::Word');
	return '' if $use->content ne 'use' and $use->content ne 'no';
	# The use or no opens its statement
	return 1 if !$before or $before->isa('PPI::Token::Label');
	return $before->isa('PPI::Token::Structure') && $before->content =~ /\A[;{}]\z/;
}

# Assuming we are currently parsing the word 'x' -- alone, or glued to
# the digits of a number when $digits is true (x3 in $a x3, which is
# $a x 3) -- return true if previous tokens imply the x is an operator,
# false otherwise.
sub _current_x_is_operator {
	my ( $self, $digits ) = @_;
	return if !@{$self->{tokens}};

	my ($prev, $prevprev) = $self->_previous_significant_tokens(2);
	return if !$prev;

	# In the filehandle slot of print $fh LIST perl reads the whole word
	# after the handle (toke.c, case '$': only a binary-operator keyword
	# keeps XOPERATOR), so print $fh x3() calls x3, while the keyword x
	# stays the operator (print $s x 3).
	return !$digits if $self->_after_scalar_filehandle;

	# After a builtin that takes an operand (print x3(), return x3(),
	# sort x3 @l, ... if x3()) perl expects a term, and x is the
	# repetition operator only where it expects an operator (toke.c:
	# case 'x' tests PL_expect == XOPERATOR), so x, x3 are words.
	return !$self->__current_token_is_forced_word('x') && !$self->_term_expected
		if $prev->isa('PPI::Token::Word');

	# After the } of a block that ends a statement (sub x3 { } x3();) or
	# takes a list (map { } x3()) perl expects a statement or a term, and
	# x is the repetition operator only where it expects an operator
	# (toke.c: case 'x' tests PL_expect == XOPERATOR), so x, x3 are words.
	return (!$prev->isa('PPI::Token::Operator') || $X_CAN_FOLLOW_OPERATOR{$prev})
		&& (!$prev->isa('PPI::Token::Structure') || $X_CAN_FOLLOW_STRUCTURE{$prev})
		&& !$prev->isa('PPI::Token::Label')
		&& !$self->_after_statement_block
	;
}


# Assuming we are at the end of parsing the current token that could be a word,
# a wordlike operator, or a version string, try to determine whether context
# before or after it forces it to be a bareword. This method is only useful
# during tokenization.
sub __current_token_is_forced_word {
	my ( $t, $word ) = @_;

	# A lexical sub in scope is called by its bare name, also where the
	# name is a keyword's (my sub s { ... } s(1)) -- but not after a term,
	# where perl expects an operator ($n x 3 stays a repetition).
	return 1 if $t->{lexical_subs} and defined $word
		and $t->_lexical_sub_in_scope($word) and !$t->_after_term;

	# Check if forced by preceding tokens.

	my ( $prev, $prevprev ) = $t->_previous_significant_tokens(2);
	if ( !$prev ) {
		pos $t->{line} = $t->{line_cursor};
	}
	else {
		my $content = $prev->{content};

		# We are forced if we are a method name.
		# '->' will always be an operator, so we don't check its type.
		return 1 if $content eq '->';

		# If we are contained in a pair of curly braces, we are probably a
		# forced bareword hash key. '{' is never a word or operator, so we
		# don't check its type.
		pos $t->{line} = $t->{line_cursor};
		return 1 if $content eq '{' and $t->{line} =~ /\G\s*\}/gc;

		# The name of an element in a dereference block, ${name[0]} or
		# @{name{a, b}}: perl reads an identifier straight after the { of a
		# sigil (toke.c scan_ident), and a [ or { after it makes the block
		# that element, keyword or not -- ${m{q}} is $m{q}, ${y[1]} is $y[1]
		# (but ${sub{...}} is not, as in perl).
		return 1 if $content eq '{' and $prevprev
			and $prevprev->isa('PPI::Token::Cast')
			and $prevprev->{content} =~ /^(?:\$|\@|%|&|\*|\$#)$/
			and ( $t->{line} =~ /\G\s*\[/gc
				or ( ( !defined $word or $word ne 'sub' ) and $t->{line} =~ /\G\s*\{/gc ) );

		# sub, package, use, and no all indicate that what immediately follows
		# is a word not an operator or (in the case of sub and package) a
		# version string.  However, we don't want to be fooled by 'package
		# package v10' or 'use no v10'. We're a forced package unless we're
		# preceded by 'package sub', in which case we're a version string.
		# We also have to make sure that the sub/package/etc doing the forcing
		# is not a method call.
		if( $USUALLY_FORCES{$content}) {
			return if defined $word and $word =~ /^v[0-9]+$/ and ( $content eq "use" or $content eq "no" );
			return 1 if not $prevprev;
			return 1 if not $USUALLY_FORCES{$prevprev->content} and $prevprev->content ne '->';
			return;
		}

		# Under the class feature method names a method as sub names a
		# sub: method x { ... } and method y { ... } declare x and y
		return 1 if $content eq 'method' and $prev->isa('PPI::Token::Word')
			and $t->{feature_set} and $t->{feature_set}{class}
			and !( $prevprev and $prevprev->content eq '->' );
	}
	# pos on $t->{line} is guaranteed to be set at this point.

	# Check if forced by following tokens.

	# If the word is followed by => it is probably a word, not a regex.
	return 1 if $t->{line} =~ /\G\s*=>/gc;

	# Otherwise we probably aren't forced
	return '';
}

# Lexical subs (perl 5.18): my sub NAME, state sub NAME and our sub NAME
# declare NAME for the rest of the enclosing block, and there the bare NAME
# is the sub, also where it is a keyword's name (toke.c yyl_keylookup looks
# a word up in the pad before the keyword table): after my sub s { ... },
# s(1) is a call and not a substitution.  The tokenizer keeps the declared
# names with the brace depth of their block, a bounded set that the } which
# closes that block empties again; it is only kept once a file declares one.
my %LEXICAL_SUB_DECLARATOR = map { $_ => 1 } qw( my our state );

# Called by PPI::Token::Word for the word sub, and for the word after it
# while a declaration is pending (before the new token is created).
sub _lexical_sub_word {
	my ( $self, $word ) = @_;
	if ( defined $self->{lexical_sub_pending} ) {
		my $depth = delete $self->{lexical_sub_pending};
		push @{ $self->{lexical_subs} ||= [] }, [ $word, $depth ];
		$self->{lexical_sub_depth} = $depth if !defined $self->{lexical_sub_depth};
		return;
	}
	my ( $prev ) = $self->_previous_significant_tokens(1);
	return if !$prev or !$prev->isa('PPI::Token::Word') or !$LEXICAL_SUB_DECLARATOR{ $prev->content };
	if ( defined $self->{lexical_sub_depth} ) {
		$self->{lexical_sub_pending} = $self->{lexical_sub_depth};
		return;
	}
	# The first declaration: count the braces still open before it.
	my $depth = 0;
	for my $token ( @{ $self->{tokens} } ) {
		next if !$token->isa('PPI::Token::Structure');
		$depth++ if $token->content eq '{';
		$depth-- if $token->content eq '}' and $depth;
	}
	$self->{lexical_sub_pending} = $depth;
}

# Called by _finalize_token for every token while a lexical sub is in scope.
sub _lexical_sub_scope {
	my ( $self, $token ) = @_;
	return if ref $token ne 'PPI::Token::Structure';
	if ( $token->{content} eq '{' ) {
		$self->{lexical_sub_depth}++;
	}
	elsif ( $token->{content} eq '}' ) {
		my $depth = --$self->{lexical_sub_depth};
		my @left = grep { $_->[1] <= $depth } @{ $self->{lexical_subs} };
		if ( @left ) {
			$self->{lexical_subs} = \@left;
		}
		else {
			delete $self->{lexical_subs};
			delete $self->{lexical_sub_depth};
		}
	}
}

sub _lexical_sub_in_scope {
	my ( $self, $word ) = @_;
	return scalar grep { $_->[0] eq $word } @{ $self->{lexical_subs} };
}

sub _features {
	my ( $self, $arg ) = @_;
	return $arg ? $self->{feature_set} = $arg : $self->{feature_set} || {};
}

sub _current_token_has_signatures_active { shift->{feature_set}{signatures} }

1;

=pod

=head1 NOTES

=head2 How the Tokenizer Works

Understanding the Tokenizer is not for the faint-hearted. It is by far
the most complex and twisty piece of perl I've ever written that is actually
still built properly and isn't a terrible spaghetti-like mess. In fact, you
probably want to skip this section.

But if you really want to understand, well then here goes.

=head2 Source Input and Clean Up

The Tokenizer starts by taking source in a variety of forms, sucking it
all in and merging into one big string, and doing our own internal line
split, using a "universal line separator" which allows the Tokenizer to
take source for any platform (and even supports a few known types of
broken newlines caused by mixed mac/pc/*nix editor screw ups).

The resulting array of lines is used to feed the tokenizer, and is also
accessed directly by the heredoc-logic to do the line-oriented part of
here-doc support.

=head2 Doing Things the Old Fashioned Way

Due to the complexity of perl, and after 2 previously aborted parser
attempts, in the end the tokenizer was fashioned around a line-buffered
character-by-character method.

That is, the Tokenizer pulls and holds a line at a time into a line buffer,
and then iterates a cursor along it. At each cursor position, a method is
called in whatever token class we are currently in, which will examine the
character at the current position, and handle it.

As the handler methods in the various token classes are called, they
build up an output token array for the source code.

Various parts of the Tokenizer use look-ahead, arbitrary-distance
look-behind (although currently the maximum is three significant tokens),
or both, and various other heuristic guesses.

I've been told it is officially termed a I<"backtracking parser
with infinite lookaheads">.

=head2 State Variables

Aside from the current line and the character cursor, the Tokenizer
maintains a number of different state variables.

=over

=item Current Class

The Tokenizer maintains the current token class at all times. Much of the
time is just going to be the "Whitespace" class, which is what the base of
a document is. As the tokenizer executes the various character handlers,
the class changes a lot as it moves a long. In fact, in some instances,
the character handler may not handle the character directly itself, but
rather change the "current class" and then hand off to the character
handler for the new class.

Because of this, and some other things I'll deal with later, the number of
times the character handlers are called does not in fact have a direct
relationship to the number of actual characters in the document.

=item Current Zone

Rather than create a class stack to allow for infinitely nested layers of
classes, the Tokenizer recognises just a single layer.

To put it a different way, in various parts of the file, the Tokenizer will
recognise different "base" or "substrate" classes. When a Token such as a
comment or a number is finalised by the tokenizer, it "falls back" to the
base state.

This allows proper tokenization of special areas such as __DATA__
and __END__ blocks, which also contain things like comments and POD,
without allowing the creation of any significant Tokens inside these areas.

For the main part of a document we use L<PPI::Token::Whitespace> for this,
with the idea being that code is "floating in a sea of whitespace".

=item Current Token

The final main state variable is the "current token". This is the Token
that is currently being built by the Tokenizer. For certain types, it
can be manipulated and morphed and change class quite a bit while being
assembled, as the Tokenizer's understanding of the token content changes.

When the Tokenizer is confident that it has seen the end of the Token, it
will be "finalized", which adds it to the output token array and resets
the current class to that of the zone that we are currently in.

I should also note at this point that the "current token" variable is
optional. The Tokenizer is capable of knowing what class it is currently
set to, without actually having accumulated any characters in the Token.

=back

=head2 Making It Faster

As I'm sure you can imagine, calling several different methods for each
character and running regexes and other complex heuristics made the first
fully working version of the tokenizer extremely slow.

During testing, I created a metric to measure parsing speed called
LPGC, or "lines per gigacycle" . A gigacycle is simple a billion CPU
cycles on a typical single-core CPU, and so a Tokenizer running at
"1000 lines per gigacycle" should generate around 1200 lines of tokenized
code when running on a 1200 MHz processor.

The first working version of the tokenizer ran at only 350 LPGC, so to
tokenize a typical large module such as L<ExtUtils::MakeMaker> took
10-15 seconds. This sluggishness made it unpractical for many uses.

So in the current parser, there are multiple layers of optimisation
very carefully built in to the basic. This has brought the tokenizer
up to a more reasonable 1000 LPGC, at the expense of making the code
quite a bit twistier.

=head2 Making It Faster - Whole Line Classification

The first step in the optimisation process was to add a hew handler to
enable several of the more basic classes (whitespace, comments) to be
able to be parsed a line at a time. At the start of each line, a
special optional handler (only supported by a few classes) is called to
check and see if the entire line can be parsed in one go.

This is used mainly to handle things like POD, comments, empty lines,
and a few other minor special cases.

=head2 Making It Faster - Inlining

The second stage of the optimisation involved inlining a small
number of critical methods that were repeated an extremely high number
of times. Profiling suggested that there were about 1,000,000 individual
method calls per gigacycle, and by cutting these by two thirds a significant
speed improvement was gained, in the order of about 50%.

You may notice that many methods in the C<PPI::Tokenizer> code look
very nested and long hand. This is primarily due to this inlining.

At around this time, some statistics code that existed in the early
versions of the parser was also removed, as it was determined that
it was consuming around 15% of the CPU for the entire parser, while
making the core more complicated.

A judgment call was made that with the difficulties likely to be
encountered with future planned enhancements, and given the relatively
high cost involved, the statistics features would be removed from the
Tokenizer.

=head2 Making It Faster - Quote Engine

Once inlining had reached diminishing returns, it became obvious from
the profiling results that a huge amount of time was being spent
stepping a char at a time though long, simple and "syntactically boring"
code such as comments and strings.

The existing regex engine was expanded to also encompass quotes and
other quote-like things, and a special abstract base class was added
that provided a number of specialised parsing methods that would "scan
ahead", looking out ahead to find the end of a string, and updating
the cursor to leave it in a valid position for the next call.

This is also the point at which the number of character handler calls began
to greatly differ from the number of characters. But it has been done
in a way that allows the parser to retain the power of the original
version at the critical points, while skipping through the "boring bits"
as needed for additional speed.

The addition of this feature allowed the tokenizer to exceed 1000 LPGC
for the first time.

=head2 Making It Faster - The "Complete" Mechanism

As it became evident that great speed increases were available by using
this "skipping ahead" mechanism, a new handler method was added that
explicitly handles the parsing of an entire token, where the structure
of the token is relatively simple. Tokens such as symbols fit this case,
as once we are passed the initial sigil and word char, we know that we
can skip ahead and "complete" the rest of the token much more easily.

A number of these have been added for most or possibly all of the common
cases, with most of these "complete" handlers implemented using regular
expressions.

In fact, so many have been added that at this point, you could arguably
reclassify the tokenizer as a "hybrid regex, char-by=char heuristic
tokenizer". More tokens are now consumed in "complete" methods in a
typical program than are handled by the normal char-by-char methods.

Many of the these complete-handlers were implemented during the writing
of the Lexer, and this has allowed the full parser to maintain around
1000 LPGC despite the increasing weight of the Lexer.

=head2 Making It Faster - Porting To C (In Progress)

While it would be extraordinarily difficult to port all of the Tokenizer
to C, work has started on a L<PPI::XS> "accelerator" package which acts as
a separate and automatically-detected add-on to the main PPI package.

L<PPI::XS> implements faster versions of a variety of functions scattered
over the entire PPI codebase, from the Tokenizer Core, Quote Engine, and
various other places, and implements them identically in XS/C.

In particular, the skip-ahead methods from the Quote Engine would appear
to be extremely amenable to being done in C, and a number of other
functions could be cherry-picked one at a time and implemented in C.

Each method is heavily tested to ensure that the functionality is
identical, and a versioning mechanism is included to ensure that if a
function gets out of sync, L<PPI::XS> will degrade gracefully and just
not replace that single method.

=head1 TO DO

- Add an option to reset or seek the token stream...

- Implement more Tokenizer functions in L<PPI::XS>

=head1 SUPPORT

See the L<support section|PPI/SUPPORT> in the main module.

=head1 AUTHOR

Adam Kennedy E<lt>adamk@cpan.orgE<gt>

=head1 COPYRIGHT

Copyright 2001 - 2011 Adam Kennedy.

This program is free software; you can redistribute
it and/or modify it under the same terms as Perl itself.

The full text of the license can be found in the
LICENSE file included with this module.

=cut
