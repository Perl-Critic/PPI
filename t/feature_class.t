#!/usr/bin/perl

# The class feature (perlclass, perl 5.38): class, field, method and ADJUST,
# and the includes that turn it on.  Each snippet was checked against perl
# 5.38, 5.40 and 5.42, where it needs no newer perl than that.  Many cases
# come from the tests of GH#346 (toddr-bot).  Snippets declare a class before
# naming it in :isa, as perl 5.38 to 5.42 crash on an :isa class that isn't
# declared yet (perl#20890).

use lib 't/lib';
use PPI::Test::pragmas;
use Test::More tests => 50 + ( $ENV{AUTHOR_TESTING} ? 1 : 0 );

use PPI             ();
use PPI::Test::Tree qw( test_document );
use Helper 'safe_new';

our $TODO;

# Under the feature class declares a package, in block form with a version
# (perl 5.40) and the :isa attribute
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class Base {}
		class Foo::Bar 1.23 :isa(Base) { }
	}, q{
		Statement::Include
		    Token::Word               use
		    Token::Word                   feature
		    Token::Quote::Single          'class'
		    Token::Structure              ;
		Statement::Package
		    Token::Word               class
		    Token::Word                   Base
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
		Statement::Package
		    Token::Word               class
		    Token::Word                   Foo::Bar
		    Token::Number::Float          1.23
		    Token::Operator               :
		    Token::Attribute              isa(Base)
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
	}, 'class NAME VERSION ATTRIBUTE BLOCK';
}

# The colon right after the name starts the attribute, not a label
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class Base {}
		class Foo:isa(Base);
		class Bar;
	}, q{
		Statement::Include
		    Token::Word               use
		    Token::Word                   feature
		    Token::Quote::Single          'class'
		    Token::Structure              ;
		Statement::Package
		    Token::Word               class
		    Token::Word                   Base
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
		Statement::Package
		    Token::Word               class
		    Token::Word                   Foo
		    Token::Operator               :
		    Token::Attribute              isa(Base)
		    Token::Structure              ;
		Statement::Package
		    Token::Word               class
		    Token::Word                   Bar
		    Token::Structure              ;
	}, 'class NAME:ATTRIBUTE; and class NAME;';
}

# The statement of a class in block form ends with its block
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class Bar { }
		class Foo :isa(Bar) { }
		999;
	}, q{
		Statement::Include
		    Token::Word               use
		    Token::Word                   feature
		    Token::Quote::Single          'class'
		    Token::Structure              ;
		Statement::Package
		    Token::Word               class
		    Token::Word                   Bar
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
		Statement::Package
		    Token::Word               class
		    Token::Word                   Foo
		    Token::Operator               :
		    Token::Attribute              isa(Bar)
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
		Statement
		    Token::Number             999
		    Token::Structure              ;
	}, 'class NAME ATTRIBUTE BLOCK, and a statement after it';
}

# The feature applies to the rest of the line of its use too
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class'; class Bar { } class Foo :isa(Bar) { method q { 1 } }
	}, q{
		Statement::Include
		    Token::Word                        use
		    Token::Word                            feature
		    Token::Quote::Single                   'class'
		    Token::Structure                       ;
		Statement::Package
		    Token::Word                        class
		    Token::Word                            Bar
		    Structure::Block
		        Token::Structure                   {
		        Token::Structure                   }
		Statement::Package
		    Token::Word                        class
		    Token::Word                            Foo
		    Token::Operator                        :
		    Token::Attribute                       isa(Bar)
		    Structure::Block
		        Token::Structure                   {
		        Statement::Sub
		            Token::Word                        method
		            Token::Word                            q
		            Structure::Block
		                Token::Structure                   {
		                Statement
		                    Token::Number                      1
		                Token::Structure                   }
		        Token::Structure                   }
	}, 'class code on the line of use feature';
}

# field declares a variable, with attributes (:reader is perl 5.40) and an
# initializer
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class P {
		    field $x :param :reader = 1;
		    field $h :param(hh) //= 2;
		    field $n:param;
		}
	}, q{
		Statement::Include
		    Token::Word                   use
		    Token::Word                       feature
		    Token::Quote::Single              'class'
		    Token::Structure                  ;
		Statement::Package
		    Token::Word                   class
		    Token::Word                       P
		    Structure::Block
		        Token::Structure              {
		        Statement::Variable
		            Token::Word                   field
		            Token::Symbol                     $x
		            Token::Operator                   :
		            Token::Attribute                  param
		            Token::Operator                   :
		            Token::Attribute                  reader
		            Token::Operator                   =
		            Token::Number                     1
		            Token::Structure                  ;
		        Statement::Variable
		            Token::Word                   field
		            Token::Symbol                     $h
		            Token::Operator                   :
		            Token::Attribute                  param(hh)
		            Token::Operator                   //=
		            Token::Number                     2
		            Token::Structure                  ;
		        Statement::Variable
		            Token::Word                   field
		            Token::Symbol                     $n
		            Token::Operator                   :
		            Token::Attribute                  param
		            Token::Structure                  ;
		        Token::Structure              }
	}, 'field with attributes and initializers';
}

# field declares variables of each sigil
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class P {
		    field $s;
		    field @a;
		    field %h;
		}
	}, q{
		Statement::Include
		    Token::Word                   use
		    Token::Word                       feature
		    Token::Quote::Single              'class'
		    Token::Structure                  ;
		Statement::Package
		    Token::Word                   class
		    Token::Word                       P
		    Structure::Block
		        Token::Structure              {
		        Statement::Variable
		            Token::Word                   field
		            Token::Symbol                     $s
		            Token::Structure                  ;
		        Statement::Variable
		            Token::Word                   field
		            Token::Symbol                     @a
		            Token::Structure                  ;
		        Statement::Variable
		            Token::Word                   field
		            Token::Symbol                     %h
		            Token::Structure                  ;
		        Token::Structure              }
	}, 'field of each sigil';
}

# method declares a sub; its parentheses are a signature, after attributes
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class P {
		    method m :lvalue ($a) { $a }
		    method fwd;
		}
	}, q{
		Statement::Include
		    Token::Word                            use
		    Token::Word                                feature
		    Token::Quote::Single                       'class'
		    Token::Structure                           ;
		Statement::Package
		    Token::Word                            class
		    Token::Word                                P
		    Structure::Block
		        Token::Structure                       {
		        Statement::Sub
		            Token::Word                            method
		            Token::Word                                m
		            Token::Operator                            :
		            Token::Attribute                           lvalue
		            Structure::Signature
		                Token::Structure                       (
		                Statement::Expression
		                    Token::Symbol                          $a
		                Token::Structure                       )
		            Structure::Block
		                Token::Structure                       {
		                Statement
		                    Token::Symbol                          $a
		                Token::Structure                       }
		        Statement::Sub
		            Token::Word                            method
		            Token::Word                                fwd
		            Token::Structure                           ;
		        Token::Structure                       }
	}, 'method with attribute and signature, and a forward declaration';
}

# A statement starts after the block of a method with a signature, so a * there
# starts a glob
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		method m ($x) { } *n = \&m;
	}, q{
		Statement::Include
		    Token::Word                   use
		    Token::Word                       feature
		    Token::Quote::Single              'class'
		    Token::Structure                  ;
		Statement::Sub
		    Token::Word                   method
		    Token::Word                       m
		    Structure::Signature
		        Token::Structure              (
		        Statement::Expression
		            Token::Symbol                 $x
		        Token::Structure              )
		    Structure::Block
		        Token::Structure              {
		        Token::Structure              }
		Statement
		    Token::Symbol                 *n
		    Token::Operator                   =
		    Token::Cast                       \
		    Token::Symbol                     &m
		    Token::Structure                  ;
	}, 'a glob after a method with a signature';
}

# method with a signature, an empty signature or an attribute alone
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class P {
		    method greet ($name) { }
		    method speak () { }
		    method foo :lvalue { }
		}
	}, q{
		Statement::Include
		    Token::Word                            use
		    Token::Word                                feature
		    Token::Quote::Single                       'class'
		    Token::Structure                           ;
		Statement::Package
		    Token::Word                            class
		    Token::Word                                P
		    Structure::Block
		        Token::Structure                       {
		        Statement::Sub
		            Token::Word                            method
		            Token::Word                                greet
		            Structure::Signature
		                Token::Structure                       (
		                Statement::Expression
		                    Token::Symbol                          $name
		                Token::Structure                       )
		            Structure::Block
		                Token::Structure                       {
		                Token::Structure                       }
		        Statement::Sub
		            Token::Word                            method
		            Token::Word                                speak
		            Structure::Signature
		                Token::Structure                       (
		                Token::Structure                       )
		            Structure::Block
		                Token::Structure                       {
		                Token::Structure                       }
		        Statement::Sub
		            Token::Word                            method
		            Token::Word                                foo
		            Token::Operator                            :
		            Token::Attribute                           lvalue
		            Structure::Block
		                Token::Structure                       {
		                Token::Structure                       }
		        Token::Structure                       }
	}, 'method with signature, empty signature or attribute';
}

# The word after method is its name, even if it is spelled like a quote-like
# or an operator
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class P {
		    method q { 1 }
		    method x { 2 }
		    method y { 3 }
		}
	}, q{
		Statement::Include
		    Token::Word                        use
		    Token::Word                            feature
		    Token::Quote::Single                   'class'
		    Token::Structure                       ;
		Statement::Package
		    Token::Word                        class
		    Token::Word                            P
		    Structure::Block
		        Token::Structure                   {
		        Statement::Sub
		            Token::Word                        method
		            Token::Word                            q
		            Structure::Block
		                Token::Structure                   {
		                Statement
		                    Token::Number                      1
		                Token::Structure                   }
		        Statement::Sub
		            Token::Word                        method
		            Token::Word                            x
		            Structure::Block
		                Token::Structure                   {
		                Statement
		                    Token::Number                      2
		                Token::Structure                   }
		        Statement::Sub
		            Token::Word                        method
		            Token::Word                            y
		            Structure::Block
		                Token::Structure                   {
		                Statement
		                    Token::Number                      3
		                Token::Structure                   }
		        Token::Structure                   }
	}, 'methods named q, x and y';
}

# A method's parentheses hold a signature even without the signatures
# feature, so its nameless parameters are no punctuation variables.  The
# attribute before the second signature and the brackets in the third make
# sure that the look back from a parameter to its method skips attributes
# and nested brackets
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class P {
		    method s ($) { 7 }
		    method t :lvalue ($x, $, @) { 1 }
		    method u ($a = [1, 2], %) { 1 }
		}
	}, q{
		Statement::Include
		    Token::Word                                  use
		    Token::Word                                      feature
		    Token::Quote::Single                             'class'
		    Token::Structure                                 ;
		Statement::Package
		    Token::Word                                  class
		    Token::Word                                      P
		    Structure::Block
		        Token::Structure                             {
		        Statement::Sub
		            Token::Word                                  method
		            Token::Word                                      s
		            Structure::Signature
		                Token::Structure                             (
		                Statement::Expression
		                    Token::Symbol                                $
		                Token::Structure                             )
		            Structure::Block
		                Token::Structure                             {
		                Statement
		                    Token::Number                                7
		                Token::Structure                             }
		        Statement::Sub
		            Token::Word                                  method
		            Token::Word                                      t
		            Token::Operator                                  :
		            Token::Attribute                                 lvalue
		            Structure::Signature
		                Token::Structure                             (
		                Statement::Expression
		                    Token::Symbol                                $x
		                    Token::Operator                              ,
		                    Token::Symbol                                $
		                    Token::Operator                              ,
		                    Token::Symbol                                @
		                Token::Structure                             )
		            Structure::Block
		                Token::Structure                             {
		                Statement
		                    Token::Number                                1
		                Token::Structure                             }
		        Statement::Sub
		            Token::Word                                  method
		            Token::Word                                      u
		            Structure::Signature
		                Token::Structure                             (
		                Statement::Expression
		                    Token::Symbol                                $a
		                    Token::Operator                              =
		                    Structure::Constructor
		                        Token::Structure                             [
		                        Statement
		                            Token::Number                                1
		                            Token::Operator                              ,
		                            Token::Number                                2
		                        Token::Structure                             ]
		                    Token::Operator                              ,
		                    Token::Symbol                                %
		                Token::Structure                             )
		            Structure::Block
		                Token::Structure                             {
		                Statement
		                    Token::Number                                1
		                Token::Structure                             }
		        Token::Structure                             }
	}, 'nameless method parameters without the signatures feature';
}

# Outside a method's signature, $, stays the punctuation variable, and
# ->method ( ... ) is a method call, not a method with a signature
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class P {
		    method v { local $, = 1; $self->method ($x) }
		}
	}, q{
		Statement::Include
		    Token::Word                                    use
		    Token::Word                                        feature
		    Token::Quote::Single                               'class'
		    Token::Structure                                   ;
		Statement::Package
		    Token::Word                                    class
		    Token::Word                                        P
		    Structure::Block
		        Token::Structure                               {
		        Statement::Sub
		            Token::Word                                    method
		            Token::Word                                        v
		            Structure::Block
		                Token::Structure                               {
		                Statement::Variable
		                    Token::Word                                    local
		                    Token::Magic                                       $,
		                    Token::Operator                                    =
		                    Token::Number                                      1
		                    Token::Structure                                   ;
		                Statement
		                    Token::Symbol                                  $self
		                    Token::Operator                                    ->
		                    Token::Word                                        method
		                    Structure::List
		                        Token::Structure                               (
		                        Statement::Expression
		                            Token::Symbol                                  $x
		                        Token::Structure                               )
		                Token::Structure                               }
		        Token::Structure                               }
	}, 'punctuation variables and a method named method';
}

# ADJUST is a phaser block
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class P {
		    ADJUST { 1 }
		}
	}, q{
		Statement::Include
		    Token::Word                        use
		    Token::Word                            feature
		    Token::Quote::Single                   'class'
		    Token::Structure                       ;
		Statement::Package
		    Token::Word                        class
		    Token::Word                            P
		    Structure::Block
		        Token::Structure                   {
		        Statement::Scheduled
		            Token::Word                        ADJUST
		            Structure::Block
		                Token::Structure                   {
		                Statement
		                    Token::Number                      1
		                Token::Structure                   }
		        Token::Structure                   }
	}, 'ADJUST block';
}

# As with sub END, perl takes method END as the END phaser, while a method
# named ADJUST is an ordinary method
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class P {
		    method END { 1 }
		    method ADJUST { 2 }
		}
	}, q{
		Statement::Include
		    Token::Word                        use
		    Token::Word                            feature
		    Token::Quote::Single                   'class'
		    Token::Structure                       ;
		Statement::Package
		    Token::Word                        class
		    Token::Word                            P
		    Structure::Block
		        Token::Structure                   {
		        Statement::Scheduled
		            Token::Word                        method
		            Token::Word                            END
		            Structure::Block
		                Token::Structure                   {
		                Statement
		                    Token::Number                      1
		                Token::Structure                   }
		        Statement::Sub
		            Token::Word                        method
		            Token::Word                            ADJUST
		            Structure::Block
		                Token::Structure                   {
		                Statement
		                    Token::Number                      2
		                Token::Structure                   }
		        Token::Structure                   }
	}, 'method END and method ADJUST';
}

# A lexical method (perl 5.42) ends at its block like a lexical sub
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class P {
		    my method priv { 1 }
		    method pub { 2 }
		}
	}, q{
		Statement::Include
		    Token::Word                        use
		    Token::Word                            feature
		    Token::Quote::Single                   'class'
		    Token::Structure                       ;
		Statement::Package
		    Token::Word                        class
		    Token::Word                            P
		    Structure::Block
		        Token::Structure                   {
		        Statement::Sub
		            Token::Word                        my
		            Token::Word                            method
		            Token::Word                            priv
		            Structure::Block
		                Token::Structure                   {
		                Statement
		                    Token::Number                      1
		                Token::Structure                   }
		        Statement::Sub
		            Token::Word                        method
		            Token::Word                            pub
		            Structure::Block
		                Token::Structure                   {
		                Statement
		                    Token::Number                      2
		                Token::Structure                   }
		        Token::Structure                   }
	}, 'lexical method';
}

# An anonymous method is part of a statement, like an anonymous sub
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class P {
		    method get {
		        my $m = method ($n) { $n };
		        my $l = method :lvalue { 1 };
		        my $p = method { 1 };
		    }
		}
	}, q{
		Statement::Include
		    Token::Word                                    use
		    Token::Word                                        feature
		    Token::Quote::Single                               'class'
		    Token::Structure                                   ;
		Statement::Package
		    Token::Word                                    class
		    Token::Word                                        P
		    Structure::Block
		        Token::Structure                               {
		        Statement::Sub
		            Token::Word                                    method
		            Token::Word                                        get
		            Structure::Block
		                Token::Structure                               {
		                Statement::Variable
		                    Token::Word                                    my
		                    Token::Symbol                                      $m
		                    Token::Operator                                    =
		                    Token::Word                                        method
		                    Structure::List
		                        Token::Structure                               (
		                        Statement::Expression
		                            Token::Symbol                                  $n
		                        Token::Structure                               )
		                    Structure::Block
		                        Token::Structure                               {
		                        Statement
		                            Token::Symbol                                  $n
		                        Token::Structure                               }
		                    Token::Structure                                   ;
		                Statement::Variable
		                    Token::Word                                    my
		                    Token::Symbol                                      $l
		                    Token::Operator                                    =
		                    Token::Word                                        method
		                    Token::Operator                                    :
		                    Token::Attribute                                   lvalue
		                    Structure::Block
		                        Token::Structure                               {
		                        Statement
		                            Token::Number                                  1
		                        Token::Structure                               }
		                    Token::Structure                                   ;
		                Statement::Variable
		                    Token::Word                                    my
		                    Token::Symbol                                      $p
		                    Token::Operator                                    =
		                    Token::Word                                        method
		                    Structure::Block
		                        Token::Structure                               {
		                        Statement
		                            Token::Number                                  1
		                        Token::Structure                               }
		                    Token::Structure                                   ;
		                Token::Structure                               }
		        Token::Structure                               }
	}, 'anonymous methods';
}

# Under the feature, a ternary with a method call keeps its colon
test_document q{
	use feature 'class';
	print $c ? $obj->method : 0;
}, q{
	Statement::Include
	    Token::Word               use
	    Token::Word                   feature
	    Token::Quote::Single          'class'
	    Token::Structure              ;
	Statement
	    Token::Word               print
	    Token::Symbol                 $c
	    Token::Operator               ?
	    Token::Symbol                 $obj
	    Token::Operator               ->
	    Token::Word                   method
	    Token::Operator               :
	    Token::Number                 0
	    Token::Structure              ;
}, 'ternary around ->method';

# Under the feature, class as a hash key is still a word
test_document q{
	use feature 'class';
	my %h = ( class => "Foo" );
}, q{
	Statement::Include
	    Token::Word                       use
	    Token::Word                           feature
	    Token::Quote::Single                  'class'
	    Token::Structure                      ;
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         %h
	    Token::Operator                       =
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Word                       class
	            Token::Operator                   =>
	            Token::Quote::Double              "Foo"
	        Token::Structure                  )
	    Token::Structure                      ;
}, 'class => under the feature';

# A whole class, from the tests of GH#346 (:reader is perl 5.40)
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use feature 'class';
		class Animal { }
		class Dog :isa(Animal) {
		    field $name :param :reader;
		    field $age :param = 0;
		    method speak () { return "Woof!"; }
		    method greet ($whom) {
		        print "Hello, $whom!\n";
		    }
		    ADJUST { $age = int($age); $name //= "Rex"; }
		}
	}, q{
		Statement::Include
		    Token::Word                                    use
		    Token::Word                                        feature
		    Token::Quote::Single                               'class'
		    Token::Structure                                   ;
		Statement::Package
		    Token::Word                                    class
		    Token::Word                                        Animal
		    Structure::Block
		        Token::Structure                               {
		        Token::Structure                               }
		Statement::Package
		    Token::Word                                    class
		    Token::Word                                        Dog
		    Token::Operator                                    :
		    Token::Attribute                                   isa(Animal)
		    Structure::Block
		        Token::Structure                               {
		        Statement::Variable
		            Token::Word                                    field
		            Token::Symbol                                      $name
		            Token::Operator                                    :
		            Token::Attribute                                   param
		            Token::Operator                                    :
		            Token::Attribute                                   reader
		            Token::Structure                                   ;
		        Statement::Variable
		            Token::Word                                    field
		            Token::Symbol                                      $age
		            Token::Operator                                    :
		            Token::Attribute                                   param
		            Token::Operator                                    =
		            Token::Number                                      0
		            Token::Structure                                   ;
		        Statement::Sub
		            Token::Word                                    method
		            Token::Word                                        speak
		            Structure::Signature
		                Token::Structure                               (
		                Token::Structure                               )
		            Structure::Block
		                Token::Structure                               {
		                Statement::Break
		                    Token::Word                                    return
		                    Token::Quote::Double                               "Woof!"
		                    Token::Structure                                   ;
		                Token::Structure                               }
		        Statement::Sub
		            Token::Word                                    method
		            Token::Word                                        greet
		            Structure::Signature
		                Token::Structure                               (
		                Statement::Expression
		                    Token::Symbol                                  $whom
		                Token::Structure                               )
		            Structure::Block
		                Token::Structure                               {
		                Statement
		                    Token::Word                                    print
		                    Token::Quote::Double                               "Hello, $whom!\n"
		                    Token::Structure                                   ;
		                Token::Structure                               }
		        Statement::Scheduled
		            Token::Word                                    ADJUST
		            Structure::Block
		                Token::Structure                               {
		                Statement
		                    Token::Symbol                                  $age
		                    Token::Operator                                    =
		                    Token::Word                                        int
		                    Structure::List
		                        Token::Structure                               (
		                        Statement::Expression
		                            Token::Symbol                                  $age
		                        Token::Structure                               )
		                    Token::Structure                                   ;
		                Statement
		                    Token::Symbol                                  $name
		                    Token::Operator                                    //=
		                    Token::Quote::Double                               "Rex"
		                    Token::Structure                                   ;
		                Token::Structure                               }
		        Token::Structure                               }
	}, 'a whole class';
}

# Without the feature, the four words are ordinary words, e.g. names of subs
test_document q{
	print $c ? field $x : 0;
	print $c ? method : 0;
	class("foo");
	method("foo");
	field("foo");
	my %h = ( class => 1, method => 2, field => 3, ADJUST => 4 );
}, q{
	Statement
	    Token::Word                       print
	    Token::Symbol                         $c
	    Token::Operator                       ?
	    Token::Word                           field
	    Token::Symbol                         $x
	    Token::Operator                       :
	    Token::Number                         0
	    Token::Structure                      ;
	Statement
	    Token::Word                       print
	    Token::Symbol                         $c
	    Token::Operator                       ?
	    Token::Word                           method
	    Token::Operator                       :
	    Token::Number                         0
	    Token::Structure                      ;
	Statement
	    Token::Word                       class
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Quote::Double              "foo"
	        Token::Structure                  )
	    Token::Structure                      ;
	Statement
	    Token::Word                       method
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Quote::Double              "foo"
	        Token::Structure                  )
	    Token::Structure                      ;
	Statement
	    Token::Word                       field
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Quote::Double              "foo"
	        Token::Structure                  )
	    Token::Structure                      ;
	Statement::Variable
	    Token::Word                       my
	    Token::Symbol                         %h
	    Token::Operator                       =
	    Structure::List
	        Token::Structure                  (
	        Statement::Expression
	            Token::Word                       class
	            Token::Operator                   =>
	            Token::Number                     1
	            Token::Operator                   ,
	            Token::Word                       method
	            Token::Operator                   =>
	            Token::Number                     2
	            Token::Operator                   ,
	            Token::Word                       field
	            Token::Operator                   =>
	            Token::Number                     3
	            Token::Operator                   ,
	            Token::Word                       ADJUST
	            Token::Operator                   =>
	            Token::Number                     4
	        Token::Structure                  )
	    Token::Structure                      ;
}, 'class, method, field and ADJUST without the feature';

# use experimental turns the feature on, and no experimental off again
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use experimental 'class';
		class P { }
		no experimental 'class';
		class Q;
	}, q{
		Statement::Include
		    Token::Word               use
		    Token::Word                   experimental
		    Token::Quote::Single          'class'
		    Token::Structure              ;
		Statement::Package
		    Token::Word               class
		    Token::Word                   P
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
		Statement::Include
		    Token::Word               no
		    Token::Word                   experimental
		    Token::Quote::Single          'class'
		    Token::Structure              ;
		Statement
		    Token::Word               class
		    Token::Word                   Q
		    Token::Structure              ;
	}, 'use experimental and no experimental';
}

# use experimental 'class' leaves the signatures feature alone
TODO: {
	local $TODO = 'use experimental turns signatures off for other features';
	test_document q{
		use v5.36;
		use experimental 'class';
		sub f ($y) { 1 }
	}, q{
		Statement::Include
		    Token::Word                    use
		    Token::Number::Version             v5.36
		    Token::Structure                   ;
		Statement::Include
		    Token::Word                    use
		    Token::Word                        experimental
		    Token::Quote::Single               'class'
		    Token::Structure                   ;
		Statement::Sub
		    Token::Word                    sub
		    Token::Word                        f
		    Structure::Signature
		        Token::Structure               (
		        Statement::Expression
		            Token::Symbol                  $y
		        Token::Structure               )
		    Structure::Block
		        Token::Structure               {
		        Statement
		            Token::Number                  1
		        Token::Structure               }
	}, "use experimental 'class' keeps signatures";
}

# Feature::Compat::Class turns the feature on; it has no unimport, so
# no Feature::Compat::Class changes nothing
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		use Feature::Compat::Class;
		class R { }
		no Feature::Compat::Class;
		class S;
	}, q{
		Statement::Include
		    Token::Word               use
		    Token::Word                   Feature::Compat::Class
		    Token::Structure              ;
		Statement::Package
		    Token::Word               class
		    Token::Word                   R
		    Structure::Block
		        Token::Structure          {
		        Token::Structure          }
		Statement::Include
		    Token::Word               no
		    Token::Word                   Feature::Compat::Class
		    Token::Structure              ;
		Statement::Package
		    Token::Word               class
		    Token::Word                   S
		    Token::Structure              ;
	}, 'Feature::Compat::Class';
}

# The feature ends with the block it was turned on in
TODO: {
	local $TODO = 'the class feature is not parsed (GH#299)';
	test_document q{
		{
		    use feature 'class';
		    class P;
		}
		class Q;
	}, q{
		Statement::Compound
		    Structure::Block
		        Token::Structure                  {
		        Statement::Include
		            Token::Word                       use
		            Token::Word                           feature
		            Token::Quote::Single                  'class'
		            Token::Structure                      ;
		        Statement::Package
		            Token::Word                       class
		            Token::Word                           P
		            Token::Structure                      ;
		        Token::Structure                  }
		Statement
		    Token::Word                       class
		    Token::Word                           Q
		    Token::Structure                      ;
	}, 'feature scope ends with its block';
}

# The code here needs perl 5.42, for the lexical method
ACCESSORS: {
	my $doc = safe_new \<<'END_PERL';
use feature 'class';
class Base {}
class Foo 1.23 :isa(Base) {
    field $x :param = 1;
    field %lookup;
    method m ($y) { $x }
    method fwd;
    my method priv { 1 }
    ADJUST { $x++ }
    method END { 1 }
}
class Bar :isa(Foo);
END_PERL

	TODO: {
		local $TODO = 'accessors of class statements and of package NAME BLOCK';
		# The evals make a misparse fail its test instead of ending the file
		my ( undef, @packages ) = statements( $doc, 'Package' );
		is eval { $packages[0]->namespace }, 'Foo', 'class namespace';
		is eval { $packages[0]->version }, '1.23', 'class version';
		is eval { $packages[1]->namespace }, 'Bar',
		  'class namespace before attribute';

		my @fields = statements( $doc, 'Variable' );
		is eval { $fields[0]->type }, 'field', 'field type';
		is_deeply [ eval { $fields[0]->variables } ], ['$x'], 'field variables';
		is_deeply [ eval { $fields[1]->variables } ], ['%lookup'],
		  'hash field variables';

		my @subs = grep { !$_->isa('PPI::Statement::Scheduled') }
		  statements( $doc, 'Sub' );
		is eval { $subs[0]->name }, 'm', 'method name';
		is eval { $subs[0]->forward }, '',
		  'method with block is no forward declaration';
		is eval { $subs[1]->name }, 'fwd', 'forward declared method name';
		is eval { $subs[1]->forward }, 1, 'method forward declaration';
		is eval { $subs[2]->name }, 'priv', 'lexical method name';
		is eval { $subs[2]->type }, 'my',   'lexical method type';

		my @scheduled = statements( $doc, 'Scheduled' );
		is eval { $scheduled[0]->type }, 'ADJUST', 'ADJUST block type';
		is eval { $scheduled[1]->type }, 'END',    'method END type';
		is eval { $scheduled[0]->block->content }, '{ $x++ }', 'ADJUST block';
	}
}

FEATURE_MODS: {
	my $doc = safe_new \<<'END_PERL';
use experimental 'class';
no experimental 'class';
use experimental 'signatures';
use experimental qw( class try );
use feature 'class';
use Feature::Compat::Class;
no Feature::Compat::Class;
END_PERL

	my @includes = statements( $doc, 'Include' );
	TODO: {
		local $TODO = 'feature_mods of the class feature';
		is_deeply scalar $includes[0]->feature_mods, { class => 'perl' },
		  "use experimental 'class'";
	}
	TODO: {
		local $TODO = 'feature_mods of the class feature';
		is_deeply scalar $includes[1]->feature_mods, { class => 0 },
		  "no experimental 'class'";
	}
	is_deeply scalar $includes[2]->feature_mods, { signatures => 'perl' },
	  "use experimental 'signatures'";
	TODO: {
		local $TODO = 'feature_mods of the class feature';
		is_deeply scalar $includes[3]->feature_mods,
		  { class => 'perl', try => 'perl' }, 'use experimental qw( class try )';
	}
	TODO: {
		local $TODO = 'feature_mods of the class feature';
		is_deeply scalar $includes[4]->feature_mods, { class => 'perl' },
		  "use feature 'class'";
	}
	TODO: {
		local $TODO = 'feature_mods of the class feature';
		is_deeply scalar $includes[5]->feature_mods,
		  { class => 'Feature::Compat::Class' }, 'use Feature::Compat::Class';
	}
	is $includes[6]->feature_mods, undef, 'no Feature::Compat::Class';
}

sub statements {
	my ( $doc, $class ) = @_;
	return @{ $doc->find("PPI::Statement::$class") || [] };
}
