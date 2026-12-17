# Table of Contents

1. [Contributing](#contributing) 
    1. [AI Agent Generated Content](#ai-agent-generated-content)
    2. [Issues](#issues)
    3. [Other repositories](#other-repositories)
    4. [Branches and Tags](#branches-and-tags)
    5. [Pull Request Process](#pull-request-process)
2. [Branch Naming and Issue Tagging](#branch-naming-and-issue-tagging)
    1. [Adding a Feature](#adding-a-feature)
    2. [Fixing a Bug](#fixing-a-bug)
    3. [Tagging Your Issue](#tagging-your-issue)
    4. [Pull Request Comments](#pull-request-comments)
    5. [Tests in Pull Requests](#tests-in-pull-requests)
    6. [Updating Locales](#update-locales)
3. [Project Style Guide](#project-style-guide)
    1. [Project Conventions](#project-conventions)
    2. [Linters](#linters)
    3. [Ruby Style](#ruby-style)
    4. [Syntax and Layout](#syntax-and-layout)
    5. [Classes and Modules](#classes-and-modules)
    6. [Collections](#collections)
    7. [Code Comments](#comments)
    8. [Exceptions](#exceptions)
    9. [Naming Conventions](#naming)
        1. [Variables](#variables)
        2. [Methods](#methods)
        3. [Classes and Modules](#class-and-module-naming)
4. [Javascript Style Guide](#javascript-style)
5. [HTML Style Guide](#html-style)
6. [CSS Style Guide](#css-style)

# Contributing

Thank you for your interest in contributing to the Open OnDemand project!

There is no pull request (PR) too small! Everything from simple misspellings to very
large feature requests are welcome. If you're not quite sure where to start,
take a look at our list of [good first issues].

Please note we have a [code of conduct]. We ask that you please follow it in all your
interactions with the project.

## AI Agent Generated Content

AI tools can be used to help with code, documentation, review or other contributions,
but a person must understand, review, answer questions and take responsibility for
anything they submit to this repository. 

AI agents or bots may not submit contributions or interact with the community on
someone's behalf. Content submitted without meaningful human involvement will be
rejected and closed. Additionally, accounts that repeatedly do this may be blocked
or reported.

## Issues

Issues, bug reports, questions and feature requests are always welcome. Feel
free to open an issue and use any [issue labels] as appropriate.

We use [Discourse] for general questions or for getting help. If you're unsure
of where to route your question, Discourse may be the best option.

## Other Repositories

There are other repositories to Open OnDemand that are important as well. You may want to check
these out too.

* [repository for the Open OnDemand documentation](https://github.com/OSC/ood-documentation)
* [repository for the Open OnDemand core library](https://github.com/OSC/ood_core)

## Branches and Tags

All development work happens in the `master` branch.

Once the software reaches a state to release, they tag the `v<version>` tag from the
`master` branch. At this time, on the same commit as the tag, a `release_<version>` branch is made.

Once the release branch is made maintainers will need to backport any bugfixes
to the release branch for that version. They will also make tag off of the release
branch for patch releases of that version.

Below is the basic pull request workflow for mechanics and expactations:

1.  [Fork this repo].
2.  Branch off of the master branch.
3.  Now create a pull request to this repository! At this point, a maintainer will be notified
    and will start reviewing it.
4.  If changes are being requested, don't let this discourage you! This is a
    natural part of getting changes right and ensuring quality in what we're building.

## Pull Request Process

If you have a large feature it may be preferential to open an issue and discuss
it first in case the pull requests isn't ultimately merged.

All contributor pull requests are reviewed by maintainers before merging.

Reviews may include:
* Providing documentation for any new features or enhancements
* Questions to clarify intent, scope, or edge cases
* Suggestions for follow-up issues or splitting the work into smaller PRs
* Requests for tests or manual testing findings
* Feedback on style or maintainability

We aim to keep reviews collaborative and constructive.  As discussion in PRs is normal and encouraged, 
we are open to answering questions and hearing proposed alternatives.

## Branch Naming and Issue Tagging

### Adding a feature

```git
git checkout -b feature/<short-name>-<issue#>
```

### Fixing a bug

```git
git checkout -b bug-fix/<short-name>-<issue#>
```

## Tagging your issue

A best guess is encouraged.

All new issues are reviewed weekly by the OOD team to categorize correctly regardless.

## Pull Request Notes

Pull requests should be as small as possible, with a limited and well-defined scope. Large pull requests are burdensome 
to review, and indicate that the scope of a pull request is too broad and it should be split into smaller pieces.
Pull requests that change more than 250 lines of functional code or 15 files touched will be closed without review,
unless the large size has been discussed with maintainers in an issue beforehand. Tests and generated files do not 
count toward either limit. 

If you are planning a large change, please open an issue before you start and include a proposed plan for splitting 
it into smaller pull requests, where you may include links to diffs or branches for discussion. A maintainer can 
provide feedback on the plan, but contributors are responsible for dividing up the work. For strategies on splitting 
up changes, see [Google's guide to small changes](https://google.github.io/eng-practices/review/developer/small-cls.html).

Ensure to include what issue this fixes in the **PR comment** to help with automated issue closing. Please do not
put the issue number in the title of the PR since this can make things more difficult to track for the maintainers.

## Tests in Pull Requests

Our project style guide includes the follow items about testing:

* **Any new code *must* also include testing.**
* If you need help with writing tests or are unsure how to test your PR, please include the `test help`
tag.

Including tests with pull requests is increasingly expected due to the growing backlog of untested 
behavior and merging changes without tests increases risk for the project.

When tests may not be needed: 
* Documentation only changes
* Minor refactors with no behavior changes

If you do not include tests, add a short note in the PR description that explains:
* Why tests were not added
* What manual testing was performed
* Any areas reviewers should pay close attention to

## Updating Locales

You may be adding new translatable text in your pull request. If so, please only add the English (en)
locale as we have automation in place to update the other locales when they have missing keys.

## Project Style Guide 

### Project Conventions

* Prefer **read-only** objects. You'll find mostly read only objects spread throughout this code base.
  This means that `attr_writer` or `attr_accessor` are to be avoided and only `attr_reader` should be used.
  It follows then, that most objects should accept a large number of parameters in their initializers
  and set the attributes accordingly.
* Simpler is better — if 30 lines of code can be written in 8, we prefer 8. Maintaining a large codebase
  like Open OnDemand introduces complexity, so concise code makes life easier for maintainers.
* Prefer standard library errors like `StandardError`, `ArgumentError` and so on. You should only ever
  create a new named error type if the upper layer has to branch based on errors raised and standard
  library error types are insufficient.

### Linters

For any Ruby libraries/apps there is a `.rubocop.yml` at the top of this project. If you
work in IDEs where you want to only open a part of this project, executing `rake lint:setup`
and it will copy copy lint config files to various locations. Watch out though, `rake clean`
will remove them!

### Ruby Style

In addition to the [RuboCop] rules described above, we follow common Ruby style and idioms:

* Use snake_case for method and variable names.
* Favor a functional style for methods where appropriate.
* Use parentheses more often than not, especially when it improves clarity.  

## Syntax and Layout

* Avoid more than 3 levels of nesting.

* `!` instead of `not`
* use `&&` or `||`
* use `unless` over `!if`
* `{...}` for single line block
* `do..end` for multiline block
* omit `return` for values at end of method
* Use `||=` to init variables *only if* they're not already initialized
* Use `_` for unused block variables
* Prefer
  * `map` over `collect`
  * `find` over `detect`
  * `select` over `find_all`
  * `size` over `length`
* `utf-8` encoding of source file
* 2 spaces indent
* No tabs
* avoid using semi-colons `;`
* Spaces:
  * around operators `=`, `+`, `-`, `*`, `%`
  * around curly braces `{` `}`
  * after commas , colons, and semicolons

    ```ruby
    my_hash = { one: 'el1', two: 'el2' }
    ```

* No spaces:
  * After shebang `!`
  * Around square brackets `[ ]` or parentheses `( )`

    ```ruby
    my_arr = [a, b, c]
    def my_func(arg: nil)
      if arg != something
        ...
      end
    end
    ```

* Empty line between method definitions.

    ```ruby
    def method1(arg1)
      ...
    end

    def method2(arg1)
      ...
    end
    ```

* Align successive method chains with `.method` on subsequent lines:

  ```ruby
  obj
    .compact
    .map { |elmt| ... }
  ```

* End each file with a newline.
* No trailing commas (`,`) for last element in `hash` or `array`:
* Place closing brackets for multiline statements on their own line:

  ```ruby
  # fail
    arr = [
    this = 1,
    that = 2, ]

  # pass
  arr = [
    this = 1,
    that = 2
  ]
  ```

* Empty line around `attr_` block:

  ```ruby
  class MyClass
    attr_reader   :name, :email
    attr_accessor :phone
    
    def initialize(name, email)
      @name   = name
      @email  = email
      @phone  = phone
    end
  end
  ```

### Classes and Modules

* Set `attrs` first
* Set `class << self` after `attrs`
* Set  `initialize` after `class << self`

  ```ruby
  class MyClass
    attr_reader :something, :another

    class << self
      def singleton_method
        ...
      end
    end

    def initialize
      ...
    end
  end
  ```

* Indent `private` and keep `defs` aligned with the block

  ```ruby
  class MyClass
    # public methods
    def public_method
      ...
    end
    
      private

      def my_private_method
        ...
      end
  end
  ```

### Collections

* Prefer literal array syntax over `%w` or `%i`

  ```ruby
  # fail
  arr_1 = %w(one two three)

  # pass
  arr_1 = ["one", "two", "three"]
  ```

* Instantiate with literals for all collections if possible.

  ```ruby
  # fail
  arr = Array.new()
  hsh = Hash.new()

  # pass
  arr = []
  hsh = {}
  ```

### Comments

* Comments in the code are required.
* Please use clear language with proper grammar and punctuation.
* When the intent is not obvious, explain *why* the code is written this way.
* Each class and method must include a brief description at the top explaining its purpose and intent.
```javascript
/**
 * Format passed string to snake_case. All characters become lowercase. Existing
 * underscores are unchanged and dashes become underscores. Underscores are added 
 * before locations where an uppercase character is followed by a lowercase character.
 */
function snakeCaseWords(str) { 
```

### Exceptions

* Use implicit `begin` in method

  ```ruby
  # fail
  def some_method
    begin
      ...
    rescue Psych::SyntaxError => e
      ...
      raise e
  end

  # pass
  def some_method
    ...
  rescue Psych::SyntaxError => e
    ...
    raise e
  end

## Naming

### Variables

* Use meaningful names:
  * Ruby is not a statically typed language so we need good naming for maintainability.
  * Consider using an objects type for the dummy variable if possible.
  * Otherwise, try to convey what the object being passed to the block is through the name:

    ```ruby
    arr_1 = ['one', 'two', 'three']
    arr_2 = [1, 2, 3]

    # fail
    arr_1.each { |e| puts e }
    arr_2.each { |e| puts e }

    # pass
    arr_1.each { |str| puts str }
    arr_2.each { |int| puts int }
    ```

### Methods

* Avoid `is_` in method names.
* Use `?` suffix for methods that return a `bool`.
* Use `save` for boolean return and `save!` with exception returns.
* Favor functional methods
  * break up long logic or data transformations into their own methods
* DRY out code as best you can
  
    ```ruby
    # fail
    def some_method
      if var1 && bool2 && x > y || big % small > 1
        ...
      end
    end

    def some_other_method
      if var1 && bool2 && x > y || big % small > 1
        ...
      end
    end

    # pass
    def some_method
      if conditions_true?
        ...
      end
    end

    def some_other_method
      if conditions_true?
        ...
      end
    end

    def conditions_true?
      if var1 && bool2 && x > y || big % small > 1
    end
    ```

### Class and Module Naming

* Mountain/Pascal case for Class and Module names.

  ```ruby
  class SomeCustomClass
    # code
    ...
  end
  ```

### JavaScript Style

Beyond the [ESLint] configuration files, we follow these styles:

* File names use underscores, `_`, for word separators.
* Variables are `camelCase` named and are `const` or `let`. Using `var` is discouraged.
* Function names are `camelCase`.

### Html Style

In general, when making html elements (or Ruby/Js/Etc models of)
we'll follow this style.

* IDs use underscores `_` for word separation. This follows the Rails `form_for` convention.


### CSS Style

* Applicable SCSS conventions like hyphenated variables and those variables are in the `_variables.scss` file.
* class names use hyphens, `-` for word separators. If for no other reason than to follow bootstrap
  which we use quite extensively.
* classes should mostly use relative sizes (`em` and `rem`), rarely pixel values (`px`).

[Discourse]: https://discourse.openondemand.org/
[Fork this repo]: https://help.github.com/articles/fork-a-repo/
[code of conduct]: https://github.com/OSC/ondemand/blob/master/CODE_OF_CONDUCT.md
[issue labels]: https://github.com/OSC/ondemand/labels
[good first issues]: https://github.com/OSC/ondemand/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22+
[RuboCop]: https://docs.rubocop.org/
[ESLint]: https://eslint.org/
