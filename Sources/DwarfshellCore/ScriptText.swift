import Foundation

/// The scripts in the VM speak English. Here is what they can say to the user;
/// anything else, such as an error of a program, is shown as it is.
public enum ScriptText {
    public static func shown(_ s: String) -> String {
        switch s {
        // copies.py
        case "invalid name": String(localized: "invalid name")
        case "the project is larger than 1 GB": String(localized: "the project is larger than 1 GB")
        case "the project has too many files": String(localized: "the project has too many files")
        case "this copy no longer exists": String(localized: "this copy no longer exists")
        case "the files cannot be read": String(localized: "the files cannot be read")
        case "little space is left in the VM": String(localized: "little space is left in the VM")
        case "the copy failed": String(localized: "the copy failed")
        case "restoring failed": String(localized: "restoring failed")
        // delete-project.sh
        case "The workshop cannot be removed": String(localized: "The workshop cannot be removed")
        case "Some files could not be deleted": String(localized: "Some files could not be deleted")
        // guardian.py
        case "address not public": String(localized: "address not public")
        case "the site has no public address": String(localized: "the site has no public address")
        case "port not allowed": String(localized: "port not allowed")
        case "site names do not match": String(localized: "site names do not match")
        case "request not allowed": String(localized: "request not allowed")
        case "read with data to send": String(localized: "read with data to send")
        case "address too long for a read": String(localized: "address too long for a read")
        case "blocked by the user": String(localized: "blocked by you")
        case "on the list of dangerous sites": String(localized: "on the list of dangerous sites")
        case "denied": String(localized: "denied")
        case "part of a page": String(localized: "part of a page")
        case "not encrypted": String(localized: "not encrypted")
        case "no answer": String(localized: "no answer")
        case "too many questions": String(localized: "too many questions")
        case "a key inside a longer value": String(localized: "a key inside a longer value")
        case "a key outside its header": String(localized: "a key outside its header")
        case "many refused requests": String(localized: "many refused requests")
        // add-browser.sh
        case "Downloading the browser": String(localized: "Downloading the browser")
        case "Adding the libraries it needs": String(localized: "Adding the libraries it needs")
        case "Putting the browser in the project": String(localized: "Putting the browser in the project")
        case "The browser cannot be downloaded": String(localized: "The browser cannot be downloaded")
        case "The downloaded browser is not the expected one: it was thrown away": String(localized: "The downloaded browser is not the expected one: it was thrown away")
        case "Its libraries could not be added: the project must be able to read ports.ubuntu.com": String(localized: "Its libraries could not be added: the project must be able to read ports.ubuntu.com")
        case "The browser does not start in the project": String(localized: "The browser does not start in the project")
        // prepare-*.sh
        case "Checking the isolation": String(localized: "Checking the isolation")
        case "Installing LXD": String(localized: "Installing LXD")
        case "Installing Workshop": String(localized: "Installing Workshop")
        case "Installing the site control": String(localized: "Installing the site control")
        case "The workshop does not answer": String(localized: "The workshop does not answer")
        case "The site control does not start": String(localized: "The site control does not start")
        case "The folder already exists but its workshop does not: it must be checked by hand": String(localized: "The folder already exists but its workshop does not: it must be checked by hand")
        case "The definition of the workshop was changed from inside: it must be checked by hand": String(localized: "The definition of the workshop was changed from inside: it must be checked by hand")
        case "The network is not isolated: run prepare-vm.sh": String(localized: "The rules that isolate the network are not active")
        default: withName(s)
        }
    }

    private static func withName(_ s: String) -> String {
        if s.hasPrefix("Creating the virtual machine ") { return String(localized: "Creating the virtual machine (only the first time, it can take a few minutes)") }
        if s.hasPrefix("Starting the virtual machine ") { return String(localized: "Starting the virtual machine") }
        if s.hasPrefix("The VM "), s.hasSuffix(" can read folders of the Mac: it will not be used") { return String(localized: "The virtual machine can read folders of the Mac: it will not be used") }
        for (start, of) in named where s.hasPrefix(start) { return of(String(s.dropFirst(start.count))) }
        return s
    }

    private static let named: [(String, @Sendable (String) -> String)] = [
        ("Preparing the workshop of the project ", { String(localized: "Preparing the workshop of the project \($0)") }),
        ("The workshop is in an unexpected state: ", { String(localized: "The workshop is in an unexpected state: \($0)") }),
        ("The workshop is not ready: ", { String(localized: "The workshop is not ready: \($0)") }),
    ]
}
