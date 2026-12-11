#!/usr/bin/perl

# The syntax Object::Pad has beyond the class feature: role, :does, BUILD,
# APPLY, ADJUST :params, field initialiser blocks and has.  Each snippet was
# checked against Object::Pad 0.825 on perl 5.32, except those with has,
# which Object::Pad dropped in 0.813, and were checked against 0.812.
# Statements like inherit and apply need nothing beyond the plain statement
# that PPI already makes of them.

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 29 + ( $ENV{AUTHOR_TESTING} ? 1 : 0 );

use PPI             ();
use PPI::Test::Tree qw( test_document );
use Helper 'safe_new';

our $TODO;

# A role declares a package, like a class, in block and statement form, with
# a version and attributes
TODO: {
	local $TODO = 'Object::Pad syntax is not parsed';
	test_document q{
		use Object::Pad;
		role R1 { }
		role R2 1.0 :does(R1) { }
		role R3:does(R1);
	}, q{
		Statement::Include
		    Token::Word               use
		    Token::Word                   Object::Pad
		    Token::Structure              ;
		Statement::Package
		    Token::Word               role
		    Token::Word                   R1
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
		Statement::Package
		    Token::Word               role
		    Token::Word                   R2
		    Token::Number::Float          1.0
		    Token::Operator               :
		    Token::Attribute              does(R1)
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
		Statement::Package
		    Token::Word               role
		    Token::Word                   R3
		    Token::Operator               :
		    Token::Attribute              does(R1)
		    Token::Structure              ;
	}, 'role NAME BLOCK, with VERSION and ATTRIBUTE, and role NAME:ATTRIBUTE;';
}

TODO: {
	local $TODO = 'Object::Pad syntax is not parsed';
	test_document q{
		use Object::Pad;
		role R :compat(invokable) { }
	}, q{
		Statement::Include
		    Token::Word               use
		    Token::Word                   Object::Pad
		    Token::Structure              ;
		Statement::Package
		    Token::Word               role
		    Token::Word                   R
		    Token::Operator               :
		    Token::Attribute              compat(invokable)
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
	}, 'role NAME :compat(invokable) BLOCK';
}

TODO: {
	local $TODO = 'Object::Pad syntax is not parsed';
	test_document q{
		use Object::Pad;
		role R { }
		class B { }
		class C :isa(B) :does(R) { }
	}, q{
		Statement::Include
		    Token::Word               use
		    Token::Word                   Object::Pad
		    Token::Structure              ;
		Statement::Package
		    Token::Word               role
		    Token::Word                   R
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
		Statement::Package
		    Token::Word               class
		    Token::Word                   B
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
		Statement::Package
		    Token::Word               class
		    Token::Word                   C
		    Token::Operator               :
		    Token::Attribute              isa(B)
		    Token::Operator               :
		    Token::Attribute              does(R)
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
	}, 'class NAME :isa(...) :does(...) BLOCK';
}

TODO: {
	local $TODO = 'Object::Pad syntax is not parsed';
	test_document q{
		use Object::Pad;
		role R { }
		class B 1.0 { }
		class C {
		    inherit B 1.0;
		    apply R;
		}
	}, q{
		Statement::Include
		    Token::Word                       use
		    Token::Word                           Object::Pad
		    Token::Structure                      ;
		Statement::Package
		    Token::Word                       role
		    Token::Word                           R
		    Structure::Block
		        Token::Structure                  {
		        Token::Structure                  }
		Statement::Package
		    Token::Word                       class
		    Token::Word                           B
		    Token::Number::Float                  1.0
		    Structure::Block
		        Token::Structure                  {
		        Token::Structure                  }
		Statement::Package
		    Token::Word                       class
		    Token::Word                           C
		    Structure::Block
		        Token::Structure                  {
		        Statement
		            Token::Word                       inherit
		            Token::Word                           B
		            Token::Number::Float                  1.0
		            Token::Structure                      ;
		        Statement
		            Token::Word                       apply
		            Token::Word                           R
		            Token::Structure                      ;
		        Token::Structure                  }
	}, 'inherit and apply';
}

# A method without a body is one the role requires, as is the older requires
TODO: {
	local $TODO = 'Object::Pad syntax is not parsed';
	test_document q{
		use Object::Pad;
		role R {
		    method name;
		    requires other;
		}
	}, q{
		Statement::Include
		    Token::Word                   use
		    Token::Word                       Object::Pad
		    Token::Structure                  ;
		Statement::Package
		    Token::Word                   role
		    Token::Word                       R
		    Structure::Block
		        Token::Structure              {
		        Statement::Sub
		            Token::Word                   method
		            Token::Word                       name
		            Token::Structure                  ;
		        Statement
		            Token::Word                   requires
		            Token::Word                       other
		            Token::Structure                  ;
		        Token::Structure              }
	}, 'required methods';
}

# The block initialises the field, and needs no semicolon after it
TODO: {
	local $TODO = 'Object::Pad syntax is not parsed';
	test_document q{
		use Object::Pad;
		class C {
		    field $f :param { [] }
		    method m { 1 }
		}
	}, q{
		Statement::Include
		    Token::Word                                 use
		    Token::Word                                     Object::Pad
		    Token::Structure                                ;
		Statement::Package
		    Token::Word                                 class
		    Token::Word                                     C
		    Structure::Block
		        Token::Structure                            {
		        Statement::Variable
		            Token::Word                                 field
		            Token::Symbol                                   $f
		            Token::Operator                                 :
		            Token::Attribute                                param
		            Structure::Block
		                Token::Structure                            {
		                Statement
		                    Structure::Constructor
		                        Token::Structure                            [
		                        Token::Structure                            ]
		                Token::Structure                            }
		        Statement::Sub
		            Token::Word                                 method
		            Token::Word                                     m
		            Structure::Block
		                Token::Structure                            {
		                Statement
		                    Token::Number                               1
		                Token::Structure                            }
		        Token::Structure                            }
	}, 'field VAR ATTRIBUTE BLOCK';
}

# Only a brace right after the variable and its attributes is an initialiser
TODO: {
	local $TODO = 'Object::Pad syntax is not parsed';
	test_document q{
		use Object::Pad;
		my %h = ( a => 1 );
		class C {
		    field $f = $h{a};
		}
	}, q{
		Statement::Include
		    Token::Word                            use
		    Token::Word                                Object::Pad
		    Token::Structure                           ;
		Statement::Variable
		    Token::Word                            my
		    Token::Symbol                              %h
		    Token::Operator                            =
		    Structure::List
		        Token::Structure                       (
		        Statement::Expression
		            Token::Word                            a
		            Token::Operator                        =>
		            Token::Number                          1
		        Token::Structure                       )
		    Token::Structure                           ;
		Statement::Package
		    Token::Word                            class
		    Token::Word                                C
		    Structure::Block
		        Token::Structure                       {
		        Statement::Variable
		            Token::Word                            field
		            Token::Symbol                              $f
		            Token::Operator                            =
		            Token::Symbol                              $h
		            Structure::Subscript
		                Token::Structure                       {
		                Statement::Expression
		                    Token::Word                            a
		                Token::Structure                       }
		            Token::Structure                           ;
		        Token::Structure                       }
	}, 'field VAR = SUBSCRIPT';
}

# has is the older field, removed in Object::Pad 0.813
TODO: {
	local $TODO = 'Object::Pad syntax is not parsed';
	test_document q{
		use Object::Pad 0.807;
		class C {
		    has $h :param = 1;
		    has @list { 1, 2 }
		}
	}, q{
		Statement::Include
		    Token::Word                          use
		    Token::Word                              Object::Pad
		    Token::Number::Float                     0.807
		    Token::Structure                         ;
		Statement::Package
		    Token::Word                          class
		    Token::Word                              C
		    Structure::Block
		        Token::Structure                     {
		        Statement::Variable
		            Token::Word                          has
		            Token::Symbol                            $h
		            Token::Operator                          :
		            Token::Attribute                         param
		            Token::Operator                          =
		            Token::Number                            1
		            Token::Structure                         ;
		        Statement::Variable
		            Token::Word                          has
		            Token::Symbol                            @list
		            Structure::Block
		                Token::Structure                     {
		                Statement
		                    Token::Number                        1
		                    Token::Operator                          ,
		                    Token::Number                            2
		                Token::Structure                     }
		        Token::Structure                     }
	}, 'has';
}

TODO: {
	local $TODO = 'Object::Pad syntax is not parsed';
	test_document q{
		use Object::Pad ':experimental(apply_phaser)';
		role R {
		    APPLY ($mop) { }
		}
		class C {
		    BUILD (@args) { }
		}
	}, q{
		Statement::Include
		    Token::Word                            use
		    Token::Word                                Object::Pad
		    Token::Quote::Single                       ':experimental(apply_phaser)'
		    Token::Structure                           ;
		Statement::Package
		    Token::Word                            role
		    Token::Word                                R
		    Structure::Block
		        Token::Structure                       {
		        Statement::Scheduled
		            Token::Word                            APPLY
		            Structure::Signature
		                Token::Structure                       (
		                Statement::Expression
		                    Token::Symbol                          $mop
		                Token::Structure                       )
		            Structure::Block
		                Token::Structure                       {
		                Token::Structure                       }
		        Token::Structure                       }
		Statement::Package
		    Token::Word                            class
		    Token::Word                                C
		    Structure::Block
		        Token::Structure                       {
		        Statement::Scheduled
		            Token::Word                            BUILD
		            Structure::Signature
		                Token::Structure                       (
		                Statement::Expression
		                    Token::Symbol                          @args
		                Token::Structure                       )
		            Structure::Block
		                Token::Structure                       {
		                Token::Structure                       }
		        Token::Structure                       }
	}, 'APPLY and BUILD phasers with signatures';
}

TODO: {
	local $TODO = 'Object::Pad syntax is not parsed';
	test_document q{
		use Object::Pad;
		class C {
		    ADJUST :params (:$x = 1) { }
		}
	}, q{
		Statement::Include
		    Token::Word                            use
		    Token::Word                                Object::Pad
		    Token::Structure                           ;
		Statement::Package
		    Token::Word                            class
		    Token::Word                                C
		    Structure::Block
		        Token::Structure                       {
		        Statement::Scheduled
		            Token::Word                            ADJUST
		            Token::Operator                            :
		            Token::Attribute                           params
		            Structure::Signature
		                Token::Structure                       (
		                Statement::Expression
		                    Token::Operator                        :
		                    Token::Symbol                          $x
		                    Token::Operator                        =
		                    Token::Number                          1
		                Token::Structure                       )
		            Structure::Block
		                Token::Structure                       {
		                Token::Structure                       }
		        Token::Structure                       }
	}, 'ADJUST :params';
}

# Without Object::Pad, has is an ordinary word, as Moose has it
test_document q{
	use Moose;
	has name => ( is => 'ro' );
}, q{
	Statement::Include
	    Token::Word                       use
	    Token::Word                           Moose
	    Token::Structure                      ;
	Statement
	    Token::Word                       has
	    Token::Word                           name
	    Token::Operator                       =>
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Word                       is
	            Token::Operator                   =>
	            Token::Quote::Single              'ro'
	        Token::Structure                  )
	    Token::Structure                      ;
}, 'Moose has';

# The class feature of perl itself has neither role nor has
test_document q{
	use feature 'class';
	sub role { 1 }
	sub has { 1 }
	role R;
	has $x;
}, q{
	Statement::Include
	    Token::Word                use
	    Token::Word                    feature
	    Token::Quote::Single           'class'
	    Token::Structure               ;
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    role
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement::Sub
	    Token::Word                sub
	    Token::Word                    has
	    Structure::Block
	        Token::Structure           {
	        Statement
	            Token::Number              1
	        Token::Structure           }
	Statement
	    Token::Word                role
	    Token::Word                    R
	    Token::Structure               ;
	Statement
	    Token::Word                has
	    Token::Symbol                  $x
	    Token::Structure               ;
}, 'role and has under the class feature';

ACCESSORS: {
	my $doc = safe_new \<<'END_PERL';
use Object::Pad ':experimental(apply_phaser)';
role Base { }
role R 1.5 :does(Base) {
    APPLY ($mop) { }
}
class C {
    field $f :param { 1 }
    BUILD (@args) { }
    ADJUST :params (:$x) { }
}
END_PERL

	local $TODO = 'Object::Pad syntax is not parsed';
	# The evals make a misparse fail its test instead of ending the file
	my @packages = statements( $doc, 'Package' );
	is eval { $packages[1]->namespace }, 'R',   'role namespace';
	is eval { $packages[1]->version },   '1.5', 'role version';

	my ($field) = statements( $doc, 'Variable' );
	is eval { $field->type }, 'field', 'type of field with block';
	is_deeply [ eval { $field->variables } ], ['$f'],
	  'variables of field with block';

	my @scheduled = statements( $doc, 'Scheduled' );
	is eval { $scheduled[0]->type }, 'APPLY',  'APPLY phaser type';
	is eval { $scheduled[1]->type }, 'BUILD',  'BUILD phaser type';
	is eval { $scheduled[2]->type }, 'ADJUST', 'ADJUST :params phaser type';
}

HAS: {
	my $doc = safe_new \<<'END_PERL';
use Object::Pad 0.807;
class C {
    has @list { 1 }
}
END_PERL

	local $TODO = 'Object::Pad syntax is not parsed';
	my ($has) = statements( $doc, 'Variable' );
	is eval { $has->type }, 'has', 'has type';
	is_deeply [ eval { $has->variables } ], ['@list'], 'has variables';
}

FEATURE_MODS: {
	my $doc = safe_new \<<'END_PERL';
use Object::Pad;
no Object::Pad;
END_PERL

	my @includes = statements( $doc, 'Include' );
	TODO: {
		local $TODO = 'Object::Pad syntax is not parsed';
		is_deeply scalar $includes[0]->feature_mods, { class => 'Object::Pad' },
		  'use Object::Pad';
	}
	is $includes[1]->feature_mods, undef, 'no Object::Pad';
}

sub statements {
	my ( $doc, $class ) = @_;
	return @{ $doc->find("PPI::Statement::$class") || [] };
}
