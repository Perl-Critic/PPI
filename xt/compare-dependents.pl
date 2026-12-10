use strictures 2;
use experimental qw( signatures postderef );
use IO::All;

=head1 NAME

compare-dependents.pl - list dependents whose status differs between two runs

=head1 SYNOPSIS

    gh run download <base run id> -R Perl-Critic/PPI -n status -D base
    gh run download <branch run id> -R Perl-Critic/PPI -n status -D branch
    perl xt/compare-dependents.pl base/status.txt branch/status.txt

Takes the C<status> artifacts of two runs of the "test dependent modules"
workflow, usually one of master and one of a branch, and prints each status
change with the dists it applies to, such as C<FAIL -E<gt> WARN (2): ...>.
Dists are matched by name without their version, so a release between the two
runs doesn't count as a change. Dists that only one run has show as
C<MISSING>.

=cut

my ( $base_file, $branch_file ) = @ARGV;
die "usage: $0 <base status.txt> <branch status.txt>\n"
  if not $base_file or not $branch_file;

sub dist_name ($base_id) { $base_id =~ s/-v?[\d._]+(?:-TRIAL)?$//r }

sub read_status ($file) {
    my %status;
    for my $line ( io($file)->chomp->slurp ) {
        next unless    #
          my ( $status, $id ) = $line =~ /^(\w+)(?: \(TODO.*?\))?: (\S+)/;
        $status{ dist_name($id) } = $status;
    }
    return \%status;
}

my ( $base, $branch ) = map read_status($_), $base_file, $branch_file;
my %all = map +( $_ => 1 ), keys $base->%*, keys $branch->%*;
my %changes;
for my $dist ( sort keys %all ) {
    my ( $before, $after ) = map $_->{$dist} // "MISSING", $base, $branch;
    next if $before eq $after;
    push $changes{"$before -> $after"}->@*, $dist;
}
printf "%d dists in base, %d in branch\n", scalar keys $base->%*,
  scalar keys $branch->%*;
print "$_ (" . $changes{$_}->@* . "): $changes{$_}->@*\n"
  for sort keys %changes;
print "no status changes\n" if not %changes;
