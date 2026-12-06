{
  writeShellApplication,
  curl,
  jq,
  openssh,
  coreutils,
  gnugrep,
  gnused,
  gawk,
  glibc,
}:
writeShellApplication {
  name = "cheburcheck-monitor";
  runtimeInputs = [curl jq openssh coreutils gnugrep gnused gawk glibc.getent];
  text = builtins.readFile ./monitor.sh;
}
