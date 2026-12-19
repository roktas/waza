# Local file primitives for relay.lua. Only the relay interprets exchange data.
use strict;
use warnings;
use Fcntl qw(:DEFAULT :flock :mode);
use Digest::SHA qw(sha256_hex);
use Errno qw(ENOENT EEXIST);

my ($op, $id, $expected, $until, $remove) = @ARGV;
if ($op eq 'digest') { local $/; print sha256_hex(scalar <STDIN>); exit }
my $root = $^O eq 'darwin' ? $ENV{TMPDIR} : $^O eq 'linux' ? $ENV{XDG_RUNTIME_DIR} : undef;
die "Missing local runtime directory\n" unless defined $root && $root =~ m{\A/} && $root !~ m{(?:^|/)\.\.?(/|$)};
$root =~ s{/+\z}{};
my @root = lstat $root;
die "Unsafe runtime directory\n" unless @root && S_ISDIR($root[2]) && $root[4] == $< && !($root[2] & 0022);
umask 0077;
my $dir = "$root/peer";
my $admit = $op eq 'admit';
my $bind = $op eq 'bind';
if (!lstat $dir) {
    die "Cannot inspect peer directory: $!" unless $! == ENOENT;
    exit if $op eq 'scan';
    die "No exchange directory\n" unless $admit;
    mkdir($dir, 0700) or $! == EEXIST or die "mkdir: $!";
}
my @dir = lstat $dir;
die "Unsafe peer directory\n" unless @dir && S_ISDIR($dir[2]) && $dir[4] == $< && !($dir[2] & 0077);
chdir($dir) or die "chdir: $!";

sub valid { defined $_[0] && $_[0] =~ /\A[0-9a-f]{32}\z/ }
sub private_file {
    my ($file) = @_;
    my @s = ref $file ? stat $file : lstat $file;
    die "Unsafe peer file\n" unless @s && S_ISREG($s[2]) && $s[3] == 1 && $s[4] == $< && !($s[2] & 0077);
}
sub lock_file {
    my ($slot) = @_;
    sysopen(my $lock, "$slot.lock", O_RDWR|O_CREAT|O_NOFOLLOW|O_NONBLOCK, 0600) or die "lock: $!";
    private_file($lock);
    flock($lock, LOCK_EX) or die "flock: $!";
    return $lock;
}
sub read_record {
    my ($key) = @_;
    my $name = "$key.json";
    private_file($name);
    sysopen(my $fh, $name, O_RDONLY|O_NOFOLLOW|O_NONBLOCK) or die "read: $!";
    private_file($fh);
    my $raw = '';
    while (length $raw <= 1048576) {
        my $n = sysread($fh, $raw, 65536, length $raw);
        die "read: $!" unless defined $n;
        last unless $n;
    }
    die "Invalid exchange file\n" unless length($raw) && length($raw) <= 1048576 && $raw !~ /[\r\n]/;
    return $raw;
}
sub clean_temp {
    my ($path) = @_;
    if (lstat $path) {
        private_file($path);
        unlink($path) or die "temporary file: $!";
    } elsif ($! != ENOENT) { die "temporary file: $!" }
}
sub entries {
    opendir(my $dh, '.') or die "scan: $!";
    return sort map { /\A([0-9a-f]{32})\.json\z/ ? $1 : () } readdir $dh;
}
sub snapshot {
    my ($key) = @_;
    my $raw = read_record($key);
    return ("$key:" . sha256_hex($raw), $raw);
}
if ($op eq 'scan' || $op eq 'read') {
    die "Invalid ID\n" if $op eq 'read' && !valid($id);
    for my $key ($op eq 'read' ? ($id) : entries()) {
        my ($tag, $raw) = snapshot($key);
        print "$tag $raw\n";
    }
    exit;
}
die "Invalid file operation\n" unless $admit || $bind || $op eq 'replace';
die "Invalid ID\n" unless valid($id);
my $raw = do { local $/; <STDIN> };
die "Invalid record size\n" unless length($raw) && length($raw) <= 1048576;
my $gate;
my $slot = substr($id, 0, 1);
if ($admit || $bind) {
    $gate = lock_file('admit');
    my @keys = entries();
    my %drop = map { $_ => 1 } split /,/, $remove;
    my %seen;
    my %versions = map { $_ => 1 } split /,/, $expected;
    for my $prefix ('0'..'9', 'a'..'f') {
        my $lock = lock_file($prefix);
        clean_temp("$prefix.tmp");
        for my $key (grep { index($_, $prefix) == 0 } @keys) {
            my ($tag) = snapshot($key);
            $seen{$key} = $tag;
            if ($drop{$key} && $versions{$tag}) {
                unlink("$key.json") or die "cleanup: $!";
            }
        }
    }
    die "Admission changed. Repeat selection.\n" unless join(',', @seen{@keys}) eq $expected;
    die "Exchange limit reached\n" if $admit && @keys - keys(%drop) >= 64;
    $expected = $seen{$id} if $bind;
}
my $lock = lock_file($slot);
my $name = "$id.json";
if ($admit) {
    die "Exchange ID in use\n" if lstat $name;
    die "lookup: $!" unless $! == ENOENT;
} else {
    my ($tag) = snapshot($id);
    die "Exchange changed. Read status.\n" if $tag ne $expected;
}
my $tmp = "$slot.tmp";
clean_temp($tmp);
sysopen(my $out, $tmp, O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW, 0600) or die "create: $!";
print {$out} $raw or die "write: $!";
close($out) or die "close: $!";
die "Deadline expired\n" if $until && time >= $until;
rename($tmp, $name) or die "replace: $!";
