# nextversion

A composite GitHub Action that computes the next release version from the previous release version, a bump type and a reference version.

## Usage

```yaml
- name: latest release
  id: latest
  run: echo "version=$(git describe --tags --abbrev=0 2>/dev/null || echo 0.0.0)" >> "$GITHUB_OUTPUT"

- name: compute next version
  id: nextversion
  uses: swiftty/nextversion-refver@v0.0.1
  with:
    bump: update
    minor_ref: 4.1.0          # reference version (x.y.z) such as a dependency API version
    from: ${{ steps.latest.outputs.version }}
    tag_prefix: v              # optional tag prefix

- run: echo "next=${{ steps.nextversion.outputs.tag }}"
  # => next=v1.40100.0
```

When `from` is empty, the highest `x.y.z` tag in the repository is used as the previous version.

## Inputs

| input        | required | description                                                                                      |
| ------------ | -------- | ------------------------------------------------------------------------------------------------ |
| `bump`       | yes      | `breaking` or `update`                                                                           |
| `minor_ref`  | yes      | Reference version (`x.y.z`) encoded as `x00y00z` into `minor`. Used by both bump types |
| `from`       | yes      | Previous release version (`x.y.z`, `tag_prefix` allowed)                                         |
| `tag_prefix` | no       | Tag prefix (e.g. `v`). Stripped from `from` and added to the `tag` output                        |

## Outputs

| output    | description                                                          |
| --------- | -------------------------------------------------------------------- |
| `from`    | The previous version used for the computation (without `tag_prefix`) |
| `version` | The next version (`x.y.z`, without `tag_prefix`)                     |
| `tag`     | The next tag name (`tag_prefix` + `version`)                         |

## Bump rules

Let the previous version be `major.minor.patch`.

### `breaking`

For major changes to the library structure.

- Increment `major`
- Set `minor` to the `x00y00z` encoding of `minor_ref`
- Set `patch` to 0

Example with `minor_ref: 4.1.0`: `1.2.3` → `2.40100.0`

### `update`

Encode the reference version `minor_ref` as `x00y00z` and embed it into `minor` (`4.1.0` → `40100`).

- If the encoded value differs from the previous `minor`: set `minor` to the encoded value and `patch` to 0
- Otherwise: increment `patch`

Examples:

| from        | minor_ref | tag         |
| ----------- | --------- | ----------- |
| `1.40100.3` | `4.2.0`   | `1.40200.0` |
| `1.40100.3` | `4.1.0`   | `1.40100.4` |

The `minor` and `patch` of `minor_ref` must be 0-99 because they are embedded as `x00y00z`.

## Development

```sh
bash tests/test.sh
```
