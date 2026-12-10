# Pull request body for the flake-update workflow: one row per direct input whose lock changed.
# jq -rn --slurpfile old <old flake.lock> --slurpfile new <new flake.lock> -f <this file>
def locked($lock; $name): $lock.nodes[$lock.nodes.root.inputs[$name]].locked;
def stamp:
  if . == null then "new"
  else (.lastModified | strftime("%Y-%m-%d")) + (if .rev then " `\(.rev[0:7])`" else "" end)
  end;
def compare($o; $n):
  if $o.type == "github" and $n.type == "github" and $o.owner == $n.owner and $o.repo == $n.repo
  then "[compare](https://github.com/\($n.owner)/\($n.repo)/compare/\($o.rev)...\($n.rev))"
  else ""
  end;

"| input | from | to | diff |",
"|---|---|---|---|",
( $new[0].nodes.root.inputs | keys[] as $k
  | locked($old[0]; $k) as $o
  | locked($new[0]; $k) as $n
  | select($o != $n)
  | "| `\($k)` | \($o | stamp) | \($n | stamp) | \(compare($o; $n)) |" )
